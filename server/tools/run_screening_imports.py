#!/usr/bin/env python3
"""Run independent FCC and FTC imports from a SiteKings-owned scheduler."""

import argparse
import json
import os
from pathlib import Path
import stat
import subprocess
import sys


def credentials(path):
    with path.open(encoding="utf-8") as config:
        metadata = os.fstat(config.fileno())
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != os.getuid() or metadata.st_mode & 0o077:
            raise ValueError("Screening credential file must be private and owned by the scheduler user")
        values = json.load(config)
    keys = ("SCREENING_IMPORT_TOKEN", "FTC_API_KEY")
    if not isinstance(values, dict) or any(
        not isinstance(values.get(key), str) or not values[key].strip() for key in keys
    ):
        raise ValueError("Screening import and FTC API credentials are required")
    return {key: values[key] for key in keys}


def run_sources(values, *, run=subprocess.run):
    importer = Path(__file__).with_name("import_screening.py")
    failures = []
    for source in ("fcc", "ftc"):
        try:
            result = run([sys.executable, str(importer), source, "--publish"],
                         env={**os.environ, **values}, timeout=3600, check=False)
            if result.returncode != 0:
                failures.append(source)
        except (OSError, subprocess.TimeoutExpired):
            failures.append(source)
    if failures:
        print("Screening import failed for: " + ", ".join(failures), file=sys.stderr)
    return 1 if failures else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--secrets", required=True, type=Path)
    parser.add_argument("--check-config", action="store_true")
    args = parser.parse_args()
    try:
        values = credentials(args.secrets)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Screening scheduler configuration failed: {error}\n")
    if args.check_config:
        print("Screening scheduler credentials are configured.")
        return 0
    return run_sources(values)


if __name__ == "__main__":
    sys.exit(main())
