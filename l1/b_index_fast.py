#!/usr/bin/env python3
"""Track B (Index) L1 prototype: byte-exact with the official naive reference.

Optimisations that preserve exact output for ANY seed:
  * In-place set algebra for boolean operators (never mutates the index).
  * Lazy per-document token cache: a document is tokenised once across all
    phrase queries instead of once per phrase query.
  * heapq.nsmallest(10, ids) for the top-10 smallest ids instead of sorting
    the whole candidate set; count and sum come straight from the set.
Contract: identical to track-b/b_index.py (specs/b-index.md).
"""
from __future__ import annotations

import argparse
import heapq
import os
import re
import sys

DOCS_FILE = "docs.txt"
QUERIES_FILE = "queries.txt"
RESULTS_FILE = "results.txt"
TOKEN_RE = re.compile(rb"[a-z0-9]+")
EMPTY: frozenset[int] = frozenset()


def tokenize(text: bytes) -> list[bytes]:
    return TOKEN_RE.findall(text.lower())


def load_corpus(path: str) -> tuple[list[bytes], dict[bytes, set[int]]]:
    texts: list[bytes] = []
    index: dict[bytes, set[int]] = {}
    with open(path, "rb") as f:
        for line in f:
            if line.endswith(b"\n"):
                line = line[:-1]
            id_field, _, text = line.partition(b"\t")
            doc_id = int(id_field)
            if doc_id != len(texts):
                raise ValueError(f"document ids must be 0..N-1 in order, got {doc_id}")
            texts.append(text)
            for term in set(TOKEN_RE.findall(text.lower())):
                postings = index.get(term)
                if postings is None:
                    index[term] = {doc_id}
                else:
                    postings.add(doc_id)
    return texts, index


def run_bool(index: dict[bytes, set[int]], words: list[bytes]) -> set[int]:
    result = set(index.get(words[0], EMPTY))
    for op, term in zip(words[1::2], words[2::2]):
        postings = index.get(term, EMPTY)
        if op == b"AND":
            result.intersection_update(postings)
        elif op == b"OR":
            result.update(postings)
        elif op == b"NOT":
            result.difference_update(postings)
        else:
            raise ValueError(f"unknown operator {op!r}")
    return result


def run_phrase(index, texts, cache, terms):
    candidates = index.get(terms[0], EMPTY)
    for term in terms[1:]:
        candidates = candidates & index.get(term, EMPTY)
    k = len(terms)
    matches = []
    for doc_id in candidates:
        tokens = cache.get(doc_id)
        if tokens is None:
            tokens = cache[doc_id] = tokenize(texts[doc_id])
        for i in range(len(tokens) - k + 1):
            if tokens[i:i + k] == terms:
                matches.append(doc_id)
                break
    return matches


def format_result(doc_ids) -> str:
    top = heapq.nsmallest(10, doc_ids)
    return " ".join(str(x) for x in [len(doc_ids), sum(doc_ids)] + top)


def answer(index, texts, cache, line: bytes) -> str:
    kind, _, rest = line.partition(b" ")
    if kind == b"BOOL":
        return format_result(run_bool(index, rest.split(b" ")))
    if kind == b"PHRASE":
        if not (rest.startswith(b'"') and rest.endswith(b'"')):
            raise ValueError(f"bad phrase query {line!r}")
        return format_result(run_phrase(index, texts, cache, rest[1:-1].split(b" ")))
    raise ValueError(f"bad query {line!r}")


def main(data_dir: str, out_dir: str) -> None:
    texts, index = load_corpus(os.path.join(data_dir, DOCS_FILE))
    cache: dict[int, list[bytes]] = {}
    results = []
    with open(os.path.join(data_dir, QUERIES_FILE), "rb") as f:
        for line in f:
            if line.endswith(b"\n"):
                line = line[:-1]
            results.append(answer(index, texts, cache, line))
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, RESULTS_FILE), "w", encoding="ascii", newline="\n") as f:
        f.write("".join(r + "\n" for r in results))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Track B L1 exact prototype.")
    ap.add_argument("--data", default="/data")
    ap.add_argument("--out", default="/out")
    a = ap.parse_args()
    main(a.data, a.out)
    sys.exit(0)
