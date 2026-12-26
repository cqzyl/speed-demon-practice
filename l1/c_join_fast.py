#!/usr/bin/env python3
"""Track C (Join) L1 prototype: byte-exact with the official naive reference.

Optimisations that preserve exact output for ANY seed:
  * Hand-rolled ASCII digit / cents parsers instead of regex fullmatch.
  * Flat per-country accumulator lists instead of a Country object per key.
  * csv.reader with newline="" retained verbatim: it is the only safe way to
    match the hostiles in the spec (quoted commas/newlines, mixed line endings,
    BOM at record start).
Contract: identical to track-c/c_join.py (specs/c-join.md).
"""
from __future__ import annotations

import argparse
import csv
import os
import sys

RECORDS_FILE = "records.csv"
REGIONS_FILE = "regions.csv"
OUTPUT_FILE = "aggregates.txt"
RECORDS_HEADER = ["id", "name", "note", "region_id", "amount"]
REGIONS_HEADER = ["region_id", "country"]
BOM = "\ufeff"
UNMATCHED = "_UNMATCHED"


def parse_int(text: str) -> int:
    if not text or not text.isascii() or not text.isdigit():
        raise ValueError(f"bad integer {text!r}")
    return int(text)


def parse_cents(text: str) -> int:
    sign = -1 if text.startswith("-") else 1
    body = text[1:] if sign < 0 else text
    dot = body.find(".")
    if dot < 1 or len(body) - dot != 3:
        raise ValueError(f"bad amount {text!r}")
    whole, frac = body[:dot], body[dot + 1:]
    if not (whole.isascii() and whole.isdigit() and frac.isascii() and frac.isdigit()):
        raise ValueError(f"bad amount {text!r}")
    cents = int(whole) * 100 + int(frac)
    return -cents if sign < 0 else cents


def format_cents(cents: int) -> str:
    sign = "-" if cents < 0 else ""
    cents = abs(cents)
    return f"{sign}{cents // 100}.{cents % 100:02d}"


def load_regions(path: str) -> dict[int, str]:
    regions: dict[int, str] = {}
    with open(path, encoding="utf-8", newline="") as f:
        reader = csv.reader(f)
        if next(reader) != REGIONS_HEADER:
            raise ValueError("unexpected regions.csv header")
        for region_id, country in reader:
            regions[parse_int(region_id)] = country
    return regions


def read_records(path: str):
    with open(path, encoding="utf-8", newline="") as f:
        reader = csv.reader(f)
        for number, row in enumerate(reader):
            if len(row) != 5:
                raise ValueError(f"record {number}: expected 5 fields, got {len(row)}")
            if row[0].startswith(BOM):
                row[0] = row[0][len(BOM):]
            if number == 0:
                if row != RECORDS_HEADER:
                    raise ValueError("unexpected records.csv header")
                continue
            yield row


def main(data_dir: str, out_dir: str) -> None:
    regions = load_regions(os.path.join(data_dir, REGIONS_FILE))
    # [count, id_sum, amount_sum, min, max, names, name_bytes, note_bytes]
    countries: dict[str, list] = {}
    for record_id, name, note, region_id, amount in read_records(os.path.join(data_dir, RECORDS_FILE)):
        key = regions.get(parse_int(region_id), UNMATCHED)
        acc = countries.get(key)
        rid = parse_int(record_id)
        cents = parse_cents(amount)
        if acc is None:
            countries[key] = [1, rid, cents, cents, cents, {name},
                              len(name.encode("utf-8")), len(note.encode("utf-8"))]
        else:
            acc[0] += 1
            acc[1] += rid
            acc[2] += cents
            if cents < acc[3]:
                acc[3] = cents
            if cents > acc[4]:
                acc[4] = cents
            acc[5].add(name)
            acc[6] += len(name.encode("utf-8"))
            acc[7] += len(note.encode("utf-8"))

    lines = []
    for key in sorted(countries):
        c, sid, sam, mn, mx, names, nb, nt = countries[key]
        lines.append(" ".join((key, str(c), str(sid), format_cents(sam),
                               format_cents(mn), format_cents(mx),
                               str(len(names)), str(nb), str(nt))))
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, OUTPUT_FILE), "wb") as f:
        f.write("".join(line + "\n" for line in lines).encode("utf-8"))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Track C L1 exact prototype.")
    ap.add_argument("--data", default="/data")
    ap.add_argument("--out", default="/out")
    a = ap.parse_args()
    main(a.data, a.out)
    sys.exit(0)
