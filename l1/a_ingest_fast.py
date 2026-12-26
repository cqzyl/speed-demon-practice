#!/usr/bin/env python3
"""Speed Demon 2026 Track A (Ingest) — L1 low-overhead Python 3.12 prototype.

Byte-for-byte equivalent to the official naive reference (`reference/a_ingest.py`),
with two hot-path removals:
  1. No `datetime.strptime` / datetime objects: the hour bucket is fixed-width
     ISO-8601 prefix `ts[0:13] + ":00:00Z"` (equivalent to reference's
     `when.replace(minute=0,second=0,microsecond=0).strftime(...)` including
     for non-Z offsets, where the reference prints the wall hour with a literal Z).
  2. No `int(status)` call: 5xx is `len(status) == 3 and status[0] == "5"`.

Both equivalences are enforced by `tests/test_l1.py` against generated data
from multiple seeds and scales. This is a *correctness baseline*, not a final
race entry: 2027 rules/datasets are not published until 2027-01-27 and must be
re-checked before any code is moved to a 2027 car repo.
"""
import argparse
import os
import sys


def percentile(sorted_values, p):
    """Nearest rank: ceil(p * n / 100), 1-indexed."""
    n = len(sorted_values)
    rank = (p * n + 99) // 100
    return sorted_values[rank - 1]


def main(data_dir, out_dir):
    groups = {}          # (hour_str, endpoint) -> list[int] latency_us
    errors = {}          # (hour_str, endpoint) -> int 5xx count
    hour_cache = {}      # ts[0:13] -> hour_str (avoids repeated concat)

    with open(os.path.join(data_dir, "requests.log"), encoding="utf-8") as f:
        for line in f:
            ts, _method, endpoint, status, latency_us = line.rstrip("\n").split(" ")
            prefix = ts[:13]
            hour = hour_cache.get(prefix)
            if hour is None:
                hour = prefix + ":00:00Z"
                hour_cache[prefix] = hour
            key = (hour, endpoint)
            row = groups.get(key)
            if row is None:
                row = []
                groups[key] = row
                errors[key] = 0
            row.append(int(latency_us))
            if len(status) == 3 and status[0] == "5":
                errors[key] += 1

    lines = []
    for key in sorted(groups):
        hour, endpoint = key
        values = sorted(groups[key])
        count = len(values)
        errs = errors[key]
        lines.append(
            f"{hour} {endpoint} {count} "
            f"{percentile(values, 50)} {percentile(values, 95)} {percentile(values, 99)} "
            f"{errs} {errs * 1_000_000 // count}\n"
        )

    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "summary.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write("".join(lines))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Track A L1 prototype (byte-exact with reference).")
    parser.add_argument("--data", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    main(args.data, args.out)
    sys.exit(0)
