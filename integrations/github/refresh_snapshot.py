#!/usr/bin/env python3
"""Refresh the public repository's CSV snapshot from the approved feed."""

import argparse
import csv
from io import StringIO
from pathlib import Path
import re
from tempfile import NamedTemporaryFile
from urllib.request import Request, urlopen

URL = "https://junk.sitekings.net/v1/public/blocklist.csv"
HEADER = ["phone_number", "report_count", "distinct_installations"]
MAX_BYTES = 8 << 20


def validate(data: bytes) -> bytes:
    rows = csv.reader(StringIO(data.decode("utf-8"), newline=""), strict=True)
    if next(rows, None) != HEADER:
        raise ValueError("Unexpected CSV header")
    output = StringIO(newline="")
    writer = csv.writer(output, lineterminator="\n")
    writer.writerow(HEADER)
    previous = ""
    for row in rows:
        if len(row) != 3:
            raise ValueError("Unexpected CSV row shape")
        number, reports, installations = row
        if not re.fullmatch(r"\+1[2-9]\d{2}[2-9]\d{6}", number, re.ASCII) or number <= previous:
            raise ValueError("Invalid or unsorted feed number")
        if not all(re.fullmatch(r"[0-9]+", count) for count in (reports, installations)):
            raise ValueError("Invalid feed counts")
        if not 3 <= int(installations) <= int(reports):
            raise ValueError("Invalid corroboration count")
        writer.writerow(row)
        previous = number
    return output.getvalue().encode("utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="CSV path in the public repository checkout")
    args = parser.parse_args()
    request = Request(URL, headers={
        "Accept": "text/csv",
        "User-Agent": "BlockTheJunk-FeedMirror/1.0",
    })
    with urlopen(request, timeout=20) as response:
        if response.geturl() != URL or response.headers.get_content_type() != "text/csv":
            raise ValueError("Unexpected public feed endpoint or response type")
        data = response.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("Public feed exceeded the download limit")
    snapshot = validate(data)
    if args.output.exists() and args.output.read_bytes() == snapshot:
        return
    with NamedTemporaryFile(dir=args.output.parent, delete=False) as temporary:
        temp_path = Path(temporary.name)
        try:
            temporary.write(snapshot)
            temporary.close()
            temp_path.replace(args.output)
        finally:
            temp_path.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
