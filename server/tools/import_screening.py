#!/usr/bin/env python3
"""Build one screening snapshot from an official complaint feed."""

import argparse
import csv
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

SOURCES = {
    "fcc": "https://opendata.fcc.gov/resource/vakf-fz8e.json",
    "ftc": "https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data",
}
IMPORT_URL = "https://junk.sitekings.net/v1/admin/screening/snapshot"
MAX_BYTES = 12 * 1024 * 1024
FCC_MAX_NUMBERS = 10_000
FTC_MAX_NUMBERS = 300_000
FTC_FILE = re.compile(r"DNC_Complaint_Numbers_\d{4}-\d{2}-\d{2}\.csv")
RETRIES = 4


class SameOriginRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        current, target = urlsplit(req.full_url), urlsplit(newurl)
        if req.get_method() != "GET" or (target.scheme, target.netloc) != (current.scheme, current.netloc):
            raise ValueError("Unexpected source redirect")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def download(url, data=None, headers=None):
    request = Request(url, data=data, headers=headers or {})
    request.add_header("User-Agent", "BlockTheJunk-Importer/1.0")
    with build_opener(SameOriginRedirect()).open(request, timeout=30) as response:
        content = response.read(MAX_BYTES + 1)
    if len(content) > MAX_BYTES:
        raise ValueError("Source exceeded the download limit")
    return content.decode("utf-8-sig")


def download_retrying(url, headers=None):
    """Both agencies answer with short-lived 5xx errors, so a single failure must not lose a day of labels."""
    for attempt in range(RETRIES):
        try:
            return download(url, headers=headers)
        except (HTTPError, URLError, TimeoutError, ConnectionError) as error:
            if isinstance(error, HTTPError) and error.code < 500:
                raise
            if attempt == RETRIES - 1:
                raise
            time.sleep(2 ** attempt * 2)


def fcc_rows(start, end):
    params = {
        "$select": "caller_id_number,count(*) AS reports,max(issue_date) AS last_seen",
        "$where": f"issue_date > '{start.date()}T00:00:00' AND issue_date <= '{end.date()}T23:59:59' AND caller_id_number IS NOT NULL",
        "$group": "caller_id_number",
        "$order": "reports DESC,caller_id_number",
        "$limit": "10000",
    }
    rows = json.loads(download_retrying(SOURCES["fcc"] + "?" + urlencode(params)))
    if not isinstance(rows, list) or any(
        not isinstance(row, dict) or not {"caller_id_number", "reports", "last_seen"}.issubset(row) for row in rows
    ):
        raise ValueError("Unexpected FCC dataset schema")
    return ((r["caller_id_number"], r["reports"], r["last_seen"]) for r in rows)


def download_ftc_files(directory, start, end):
    node = shutil.which("node") or "/opt/homebrew/bin/node"
    browser_env = {key: value for key, value in os.environ.items() if key != "SCREENING_IMPORT_TOKEN"}
    browser_env.pop("FTC_API_KEY", None)
    result = subprocess.run(
        [node, str(Path(__file__).with_name("download_ftc.mjs")), str(directory),
         start.date().isoformat(), end.date().isoformat()],
        env=browser_env, stdout=subprocess.PIPE, text=True, timeout=1800, check=True,
    )
    names = json.loads(result.stdout)
    if (not isinstance(names, list) or not names or
            any(not isinstance(name, str) or not FTC_FILE.fullmatch(name) for name in names) or
            len(names) != len(set(names))):
        raise ValueError("Unexpected FTC daily file manifest")
    return [directory / name for name in names]


def ftc_rows(file):
    if not 0 < file.stat().st_size <= MAX_BYTES:
        raise ValueError(f"Unexpected FTC file size: {file.name}")
    with file.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, strict=True)
        normalized = {re.sub(r"[^a-z]", "", name.lower()): name for name in reader.fieldnames or []}
        number = normalized.get("companyphonenumber")
        occurred = normalized.get("violationdate")
        created = normalized.get("createddate")
        if not number or not (occurred or created):
            raise ValueError(f"Unexpected FTC CSV columns: {file.name}")
        rows = 0
        for row in reader:
            if None in row or None in row.values():
                raise ValueError(f"Malformed FTC CSV row: {file.name}")
            rows += 1
            yield row[number], 1, (row.get(occurred) or row.get(created) or "")
        if not rows:
            raise ValueError(f"Empty FTC CSV: {file.name}")


def timestamp(value):
    value = str(value).strip()
    try:
        stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        for pattern in ("%m/%d/%Y", "%m/%d/%Y %H:%M:%S", "%m/%d/%Y %I:%M:%S %p"):
            try:
                stamp = datetime.strptime(value, pattern)
                break
            except ValueError:
                pass
        else:
            return None
    return int((stamp if stamp.tzinfo else stamp.replace(tzinfo=timezone.utc)).timestamp())


def normalize(number):
    value = str(number).strip()
    if not re.fullmatch(r"\+?[0-9(). -]+", value):
        return None
    digits = re.sub(r"[^0-9]", "", value)
    if len(digits) == 10 and not value.startswith("+"):
        digits = "1" + digits
    return "+" + digits if re.fullmatch(r"1[2-9][0-9]{2}[2-9][0-9]{6}", digits) else None


def collect(rows, start, end, source):
    counts = {}
    oldest, newest = int(start.timestamp()), int(end.timestamp())
    for raw_number, raw_count, raw_time in rows:
        number, seen = normalize(raw_number), timestamp(raw_time)
        if not number or seen is None or not oldest < seen <= newest:
            continue
        try:
            reports = int(raw_count)
        except (TypeError, ValueError):
            continue
        if not 1 <= reports <= 1_000_000:
            continue
        count, last = counts.get(number, (0, 0))
        counts[number] = (count + reports, max(last, seen))
    if source == "ftc":
        if len(counts) > FTC_MAX_NUMBERS:
            raise ValueError(f"FTC snapshot exceeds {FTC_MAX_NUMBERS:,} candidates")
        return [(number, reports, seen) for number, (reports, seen) in sorted(counts.items())]

    ranked = sorted(counts.items(), key=lambda row: (-row[1][0], -row[1][1], row[0]))
    return [{"number": number, "reports": reports, "last_seen": seen}
            for number, (reports, seen) in ranked[:FCC_MAX_NUMBERS]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", choices=SOURCES)
    parser.add_argument("--ftc-csv", action="append", type=Path, default=[], help="Replay a local official FTC CSV without publishing")
    parser.add_argument("--as-of", help="UTC ISO timestamp for an offline FTC replay")
    parser.add_argument("--snapshot-file", type=Path, help="Write a dry-run payload to a new local file")
    parser.add_argument("--publish", action="store_true", help="Replace this source snapshot using SCREENING_IMPORT_TOKEN")
    args = parser.parse_args()
    if (args.ftc_csv and args.source != "ftc") or (args.as_of and not args.ftc_csv):
        parser.error("--ftc-csv is FTC-only and --as-of requires local FTC files")
    if args.publish and (args.ftc_csv or args.snapshot_file):
        parser.error("Local replay and snapshot file output are available only in dry runs")
    if len({file.resolve() for file in args.ftc_csv}) != len(args.ftc_csv):
        parser.error("FTC replay files must be unique")
    token = os.environ.get("SCREENING_IMPORT_TOKEN")
    if args.publish and not token:
        parser.error("SCREENING_IMPORT_TOKEN is required with --publish")
    end = datetime.now(timezone.utc)
    if args.as_of:
        cutoff = timestamp(args.as_of)
        if cutoff is None:
            parser.error("--as-of must be an ISO timestamp")
        end = datetime.fromtimestamp(cutoff, timezone.utc)
    start = end - timedelta(days=30)

    if args.source == "fcc":
        candidates = collect(fcc_rows(start, end), start, end, "fcc")
    elif args.ftc_csv:
        candidates = collect((row for file in args.ftc_csv for row in ftc_rows(file)), start, end, "ftc")
    else:
        with tempfile.TemporaryDirectory(prefix="block-the-junk-ftc-") as directory:
            files = download_ftc_files(Path(directory), start, end)
            candidates = collect((row for file in files for row in ftc_rows(file)), start, end, "ftc")
    if not candidates:
        raise ValueError("Source returned no usable numbers, existing snapshot was retained")

    snapshot = {"source": args.source, "collected_at": int(end.timestamp()), "candidates": candidates}
    if not args.publish:
        if args.snapshot_file:
            fd = os.open(args.snapshot_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as output:
                json.dump(snapshot, output, separators=(",", ":"))
        print(json.dumps({"source": args.source, "candidates": len(candidates)}))
        return

    endpoint = IMPORT_URL + ("/ftc" if args.source == "ftc" else "")
    payload = json.dumps(snapshot, separators=(",", ":")).encode()
    result = json.loads(download(endpoint, data=payload, headers={
        "Authorization": "Bearer " + token, "Content-Type": "application/json",
    }))
    if result.get("accepted") != len(candidates):
        raise ValueError("Worker did not accept the complete snapshot")
    print(json.dumps({"source": args.source, "accepted": result["accepted"]}))


if __name__ == "__main__":
    main()
