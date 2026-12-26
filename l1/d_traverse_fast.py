#!/usr/bin/env python3
"""Track D (Traverse) L1 prototype: byte-exact with the official naive reference.

Optimisations that preserve exact output for ANY seed:
  * Reusable distance / generation-stamp arrays instead of allocating a fresh
    dict or list for every one of the 200 shortest-path queries.
  * Non-negative weights (including zero) and parallel edges need no special
    case: the stamp gate plus the strict < relaxation reproduces Dijkstra.
Contract: identical to track-d/d_traverse.py (specs/d-traverse.md).
"""
from __future__ import annotations

import argparse
import heapq
import os
import sys


def read_graph(path: str):
    with open(path, encoding="ascii") as f:
        n, _m = map(int, f.readline().split())
        adj: list[list[tuple[int, int]]] = [[] for _ in range(n)]
        for line in f:
            u, v, w = line.split()
            adj[int(u)].append((int(v), int(w)))
    return adj


def read_queries(path: str):
    with open(path, encoding="ascii") as f:
        return [tuple(map(int, line.split())) for line in f]


class Dijkstra:
    """Reusable per-query scratch space; generation stamps avoid reinitialising n slots."""

    def __init__(self, n: int):
        self.best = [0] * n
        self.stamp = [0] * n
        self.gen = 0

    def shortest_path(self, adj, s: int, t: int) -> int:
        gen = self.gen = self.gen + 1
        best, stamp = self.best, self.stamp
        best[s] = 0
        stamp[s] = gen
        heap = [(0, s)]
        heappop, heappush = heapq.heappop, heapq.heappush
        while heap:
            d, u = heappop(heap)
            if stamp[u] != gen or d > best[u]:
                continue
            if u == t:
                return d
            for v, w in adj[u]:
                nd = d + w
                if stamp[v] != gen or nd < best[v]:
                    stamp[v] = gen
                    best[v] = nd
                    heappush(heap, (nd, v))
        return -1


def main(data_dir: str, out_dir: str) -> None:
    adj = read_graph(os.path.join(data_dir, "graph.txt"))
    queries = read_queries(os.path.join(data_dir, "queries.txt"))
    solver = Dijkstra(len(adj))
    answers = [solver.shortest_path(adj, s, t) for s, t in queries]
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "distances.txt"), "w", encoding="ascii", newline="\n") as f:
        f.write("".join(f"{d}\n" for d in answers))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Track D L1 exact prototype.")
    ap.add_argument("--data", default="/data")
    ap.add_argument("--out", default="/out")
    a = ap.parse_args()
    main(a.data, a.out)
    sys.exit(0)
