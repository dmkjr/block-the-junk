#!/usr/bin/env python3
"""Build the 30-day screening feed on m5-studio and publish it to DelfinIQ."""

import argparse
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

if __package__:
    from . import import_screening
else:
    import import_screening

DAY = 86400
MAX_SNAPSHOT_AGE = 2 * DAY
WINDOW = 30 * DAY
MAX_FEED_ROWS = 100_000


def credentials(path):
    with path.open(encoding="utf-8") as config:
        metadata = os.fstat(config.fileno())
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != os.getuid() or metadata.st_mode & 0o077:
            raise ValueError("Screening credential file must be private and owned by the scheduler user")
        values = json.load(config)
    if not isinstance(values, dict):
        raise ValueError("Expected a screening credential object")
    url = values.get("SCREENING_PUBLISH_URL")
    token = values.get("SCREENING_PUBLISH_TOKEN")
    if not isinstance(url, str) or not isinstance(token, str) or not token.strip():
        raise ValueError("Screening publisher URL and token are required")
    parsed = urlsplit(url)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
        raise ValueError("Screening publisher requires an HTTPS URL")
    return url, token


def write_json(path, value):
    with tempfile.NamedTemporaryFile(dir=path.parent, encoding="utf-8", mode="w", delete=False) as stream:
        temporary = Path(stream.name)
        try:
            json.dump(value, stream, separators=(",", ":"))
            stream.flush()
            os.fsync(stream.fileno())
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def source_rows(snapshots, source, generated):
    snapshot = snapshots.get(source)
    if not snapshot:
        return {}
    source_end = snapshot["collected_at"] + MAX_SNAPSHOT_AGE
    if source_end <= generated:
        return {}
    candidates = snapshot["candidates"]
    if source == "fcc":
        candidates = ((row["number"], row["reports"], row["last_seen"]) for row in candidates)
    results = {}
    for number, reports, last_seen in candidates:
        expiry = min(source_end, last_seen + WINDOW)
        if expiry > generated:
            results[number] = (reports, expiry)
    return results


def build_feed(snapshots, generated):
    fcc = source_rows(snapshots, "fcc", generated)
    ftc = source_rows(snapshots, "ftc", generated)
    rows = []
    for number in sorted(fcc.keys() | ftc.keys()):
        fcc_reports, fcc_until = fcc.get(number, (0, 0))
        ftc_reports, ftc_until = ftc.get(number, (0, 0))
        if fcc_reports + ftc_reports >= 2:
            rows.append([number, fcc_reports, ftc_reports, fcc_until, ftc_until])
    if len(rows) > MAX_FEED_ROWS:
        raise ValueError(f"Compiled feed exceeds {MAX_FEED_ROWS:,} rows")
    feed = {"generated_at": generated, "rows": rows}
    # Publish each source's snapshot end so the origin can cap the served feed at
    # the earliest source's freshness window, exactly as the Worker fallback does.
    # A source whose snapshot is stale at compile time is omitted, the same way the
    # Worker drops it from its query; its rows are already gone from the feed.
    for source in ("fcc", "ftc"):
        snapshot = snapshots.get(source)
        if not snapshot:
            continue
        source_end = snapshot["collected_at"] + MAX_SNAPSHOT_AGE
        if source_end > generated:
            feed[f"{source}_until"] = source_end
    return feed


def run_sources(state, publish, collect=import_screening.build_snapshot):
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    if state.stat().st_uid != os.getuid() or state.stat().st_mode & 0o077:
        raise ValueError("Screening state directory must be private and owned by the scheduler user")
    # Keep simultaneous manual and scheduled runs from replacing each other's files.
    with (state / "run.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        end = datetime.now(timezone.utc)
        snapshots = {}
        failures = []
        for source in ("fcc", "ftc"):
            path = state / f"{source}.json"
            try:
                snapshots[source] = collect(source, end)
                write_json(path, snapshots[source])
            except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
                failures.append(source)
                print(f"{source.upper()} refresh failed: {type(error).__name__}", file=sys.stderr)
                if path.is_file():
                    snapshots[source] = json.loads(path.read_text(encoding="utf-8"))
                else:
                    snapshots.pop(source, None)

        now = int(datetime.now(timezone.utc).timestamp())
        if len(snapshots) != 2:
            raise ValueError("Initial publication requires both FTC and FCC snapshots")
        if len(failures) == 2:
            raise ValueError("Both agency refreshes failed")
        feed = build_feed(snapshots, now)
        receipt = publish(feed)
        if receipt.get("accepted") != len(feed["rows"]):
            raise ValueError("DelfinIQ did not acknowledge the full feed")
        print(json.dumps({"agency_candidates": len(feed["rows"]), "source_failures": failures}))
        return bool(failures)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--secrets", type=Path, required=True)
    parser.add_argument("--state-dir", type=Path, required=True)
    parser.add_argument("--check-config", action="store_true")
    args = parser.parse_args()
    try:
        url, token = credentials(args.secrets)
        if args.check_config:
            print("Screening publisher credentials are configured.")
            return 0

        def publish(feed):
            return json.loads(import_screening.download(url, data=json.dumps(feed, separators=(",", ":")).encode(),
                                                       headers={"X-Screening-Key": token, "Content-Type": "application/json"}))

        return int(run_sources(args.state_dir, publish))
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Screening run failed: {type(error).__name__}\n")


if __name__ == "__main__":
    sys.exit(main())
