#!/usr/bin/env python3
"""Translate a fresh screening-label snapshot into Apple's ConstructDatabase input."""

import argparse
import json
from pathlib import Path
import re
import time


def construct_labels(snapshot, now):
    expiry = snapshot["expires_at"]
    numbers = snapshot["numbers"]
    if not isinstance(expiry, int) or expiry - now < 60 or not isinstance(numbers, list):
        raise ValueError("A fresh screening snapshot is required")
    minutes = min(15, (expiry - now) // 60)
    if any(not isinstance(number, str) or not re.fullmatch(r"\+1[2-9]\d{2}[2-9]\d{6}", number) for number in numbers):
        raise ValueError("Unexpected phone number in snapshot")
    return "".join(
        f'identities {{ key: "{number}" value {{ name: "Suspected spam" '
        f'cache_expiry_minutes: {minutes} }} }}\n'
        for number in sorted(set(numbers))
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path, help="JSON from /v1/screening/labels")
    args = parser.parse_args()
    print(construct_labels(json.loads(args.snapshot.read_text()), int(time.time())), end="")


if __name__ == "__main__":
    main()
