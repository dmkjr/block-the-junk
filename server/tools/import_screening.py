#!/usr/bin/env python3
"""Build one screening snapshot from an official complaint feed."""

import argparse
import csv
from datetime import datetime, timedelta, timezone
from html.parser import HTMLParser
from io import StringIO
import json
import os
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

SOURCES = {
    "fcc": "https://opendata.fcc.gov/resource/vakf-fz8e.json",
    "ftc": "https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data",
}
FTC_API = "https://api.ftc.gov/v0/dnc-complaints"
IMPORT_URL = "https://junk.sitekings.net/v1/admin/screening/snapshot"
MAX_BYTES = 12 * 1024 * 1024
MAX_NUMBERS = 10_000
FTC_MAX_PAGES = 400
FTC_MIN_PAGES = 20
FTC_PAUSE_SECONDS = 0.25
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


class FTCFiles(HTMLParser):
    def __init__(self):
        super().__init__()
        self.files = {}

    def handle_starttag(self, tag, attrs):
        if tag != "a":
            return
        url = urljoin(SOURCES["ftc"], dict(attrs).get("href", ""))
        parts = urlsplit(url)
        match = re.fullmatch(r"/sites/default/files/DNC_Complaint_Numbers_(\d{4}-\d{2}-\d{2})\.csv", parts.path)
        if match and parts.netloc == "www.ftc.gov" and parts.scheme == "https":
            self.files[match.group(1)] = url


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


def ftc_api_rows(start, end, key, max_pages=FTC_MAX_PAGES):
    """Newest complaints first, one request at a time. The key is rate limited well below the 20,000 an hour
    its headers report, so a run is capped and never retries a rate limit."""
    seen = set()
    for page in range(max_pages):
        if page:
            time.sleep(FTC_PAUSE_SECONDS)
        params = {
            "created_date_from": f'"{start.date()}"',
            "created_date_to": f'"{end.date()}"',
            "sort_order": "DESC",
            "items_per_page": 50,
            "offset": page * 50,
        }
        try:
            payload = json.loads(download_retrying(FTC_API + "?" + urlencode(params), headers={"X-Api-Key": key}))
        except HTTPError as error:
            # Newest complaints come first, so what was read before a rate limit is still a usable snapshot.
            if error.code == 429 and page >= FTC_MIN_PAGES:
                return
            raise
        data = payload.get("data")
        if not isinstance(data, list):
            raise ValueError("Unexpected FTC API schema")
        new_records = 0
        for item in data:
            if not isinstance(item, dict) or not isinstance(item.get("id"), str) or not isinstance(item.get("attributes"), dict):
                raise ValueError("Unexpected FTC API row")
            if item["id"] in seen:
                continue
            seen.add(item["id"])
            new_records += 1
            attributes = item["attributes"]
            yield attributes.get("company-phone-number"), 1, attributes.get("violation-date") or attributes.get("created-date")
        if len(data) < 50:
            return
        if not new_records:
            raise ValueError("FTC API did not advance to a new page")


def ftc_rows(text):
    reader = csv.DictReader(StringIO(text))
    normalized = {re.sub(r"[^a-z]", "", name.lower()): name for name in reader.fieldnames or []}
    number = normalized.get("companyphonenumber")
    occurred = normalized.get("violationdate")
    created = normalized.get("createddate")
    if not number or not (occurred or created):
        raise ValueError("Unexpected FTC CSV columns")
    for row in reader:
        yield row[number], 1, (row.get(occurred) or row.get(created) or "")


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


def collect(rows, start, end):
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
    sorted_rows = sorted(counts.items(), key=lambda row: (-row[1][0], -row[1][1], row[0]))
    return [{"number": n, "reports": count, "last_seen": seen}
            for n, (count, seen) in sorted_rows[:MAX_NUMBERS]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", choices=SOURCES)
    parser.add_argument("--ftc-csv", action="append", type=Path, default=[], help="Locally downloaded official FTC CSV")
    parser.add_argument("--ftc-api-pages", type=int, default=FTC_MAX_PAGES, help="Max pages when FTC_API_KEY is set")
    parser.add_argument("--publish", action="store_true", help="Replace this source snapshot using SCREENING_IMPORT_TOKEN")
    args = parser.parse_args()
    if args.source != "ftc" and args.ftc_csv:
        parser.error("--ftc-csv requires the ftc source")
    if not 1 <= args.ftc_api_pages <= FTC_MAX_PAGES:
        parser.error(f"--ftc-api-pages must be between 1 and {FTC_MAX_PAGES}")
    end = datetime.now(timezone.utc)
    start = end - timedelta(days=30)
    if args.source == "fcc":
        rows = fcc_rows(start, end)
    elif args.ftc_csv:
        rows = (row for file in args.ftc_csv for row in ftc_rows(file.read_text(encoding="utf-8-sig")))
    elif key := os.environ.get("FTC_API_KEY"):
        rows = ftc_api_rows(start, end, key, args.ftc_api_pages)
    else:
        index = FTCFiles()
        index.feed(download(SOURCES["ftc"]))
        urls = [url for day, url in sorted(index.files.items(), reverse=True) if day > start.date().isoformat()]
        if not urls:
            raise ValueError("FTC did not list any recent CSV files")
        rows = (row for url in urls[:10] for row in ftc_rows(download(url)))
    snapshot = {"source": args.source, "collected_at": int(end.timestamp()), "candidates": collect(rows, start, end)}
    if not args.publish:
        print(json.dumps({"source": args.source, "candidates": len(snapshot["candidates"])}))
        return
    token = os.environ.get("SCREENING_IMPORT_TOKEN")
    if not token:
        parser.error("SCREENING_IMPORT_TOKEN is required with --publish")
    if not snapshot["candidates"]:
        raise ValueError("Source returned no usable numbers, existing snapshot was retained")
    payload = json.dumps(snapshot, separators=(",", ":")).encode()
    result = json.loads(download(IMPORT_URL, data=payload, headers={
        "Authorization": "Bearer " + token, "Content-Type": "application/json",
    }))
    print(json.dumps({"source": args.source, "accepted": result["accepted"]}))


if __name__ == "__main__":
    main()
