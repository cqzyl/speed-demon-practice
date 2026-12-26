#!/usr/bin/env python3
"""L1 correctness gate for tracks B/C/D: official reference vs L1 prototypes.

    python3 -m unittest discover -s tests -v

Baselines are the sha256 values observed on GitHub Actions ubuntu-24.04
(official check.py, python:3.13-slim, seed 1 / sample), not invented numbers.
"""
import hashlib
import importlib.util
import os
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(mod_name, rel_path):
    spec = importlib.util.spec_from_file_location(mod_name, os.path.join(ROOT, rel_path))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[mod_name] = mod
    spec.loader.exec_module(mod)
    return mod


REF = {
    "b": load("ref_b", "track-b/b_index.py"),
    "c": load("ref_c", "track-c/c_join.py"),
    "d": load("ref_d", "track-d/d_traverse.py"),
}
FAST = {
    "b": load("fast_b", "l1/b_index_fast.py"),
    "c": load("fast_c", "l1/c_join_fast.py"),
    "d": load("fast_d", "l1/d_traverse_fast.py"),
}
OUT_FILE = {"b": "results.txt", "c": "aggregates.txt", "d": "distances.txt"}
CI_SAMPLE_SHA = {
    "b": "eeeec1e9319da98a6f3c664c78f93e7078fd603c25c2bb3027174e81e3638a8f",
    "c": "9035fed36823232dd41ae2d1b9d6d21aa7c73f49d8e95647e953a89d5ebe9a66",
    "d": "a4c76ed030bc7e365db33191f6cf74708fba7f25eb48d64c8c4279f2e57046a0",
}


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


class TestByteExact(unittest.TestCase):
    def compare(self, track, data_dir, expected_sha=None):
        with tempfile.TemporaryDirectory() as tmp:
            ref_out, fast_out = os.path.join(tmp, "ref"), os.path.join(tmp, "fast")
            os.makedirs(ref_out, exist_ok=True)
            os.makedirs(fast_out, exist_ok=True)
            REF[track].main(data_dir, ref_out)
            FAST[track].main(data_dir, fast_out)
            name = OUT_FILE[track]
            a, b = os.path.join(ref_out, name), os.path.join(fast_out, name)
            with open(a, "rb") as fa, open(b, "rb") as fb:
                self.assertEqual(fa.read(), fb.read())
            if expected_sha:
                self.assertEqual(sha256(a), expected_sha)
            return sha256(a)

    def test_b_tiny_seed1(self):
        self.compare("b", os.path.join(ROOT, ".data", "b", "tiny-seed1"))

    def test_b_sample_seed1_ci_baseline(self):
        d = os.path.join(ROOT, ".data", "b", "sample-seed1")
        if not os.path.isfile(os.path.join(d, "docs.txt")):
            self.skipTest("b sample-seed1 data not generated")
        self.compare("b", d, CI_SAMPLE_SHA["b"])

    def test_c_tiny_seed1(self):
        self.compare("c", os.path.join(ROOT, ".data", "c", "tiny-seed1"))

    def test_c_sample_seed1_ci_baseline(self):
        d = os.path.join(ROOT, ".data", "c", "sample-seed1")
        if not os.path.isfile(os.path.join(d, "records.csv")):
            self.skipTest("c sample-seed1 data not generated")
        self.compare("c", d, CI_SAMPLE_SHA["c"])

    def test_d_tiny_seed1(self):
        self.compare("d", os.path.join(ROOT, ".data", "d", "tiny-seed1"))

    def test_d_sample_seed1_ci_baseline(self):
        d = os.path.join(ROOT, ".data", "d", "sample-seed1")
        if not os.path.isfile(os.path.join(d, "graph.txt")):
            self.skipTest("d sample-seed1 data not generated")
        self.compare("d", d, CI_SAMPLE_SHA["d"])

    def test_b_boundary_bool_phrase_non_ascii(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = os.path.join(tmp, "in")
            os.makedirs(d)
            with open(os.path.join(d, "docs.txt"), "wb") as f:
                f.write(b"0\talpha beta gamma\n")
                f.write(b"1\tALPHA beta delta\n")
                f.write(b"2\t\xc3\xa9beta alpha\n")  # non-ASCII byte is a separator
            with open(os.path.join(d, "queries.txt"), "wb") as f:
                f.write(b'BOOL alpha AND beta OR delta NOT gamma\n')
                f.write(b'PHRASE "alpha beta"\n')
                f.write(b'PHRASE "beta gamma"\n')
                f.write(b'BOOL zzz AND alpha\n')
            self.compare("b", d)

    def test_c_boundary_bom_quotes_newlines_negatives(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = os.path.join(tmp, "in")
            os.makedirs(d)
            with open(os.path.join(d, "regions.csv"), "w", encoding="utf-8", newline="") as f:
                f.write("region_id,country\n7,Üland\n8,Testland\n")
            with open(os.path.join(d, "records.csv"), "wb") as f:
                f.write(b"\xef\xbb\xbfid,name,note,region_id,amount\r\n")
                f.write(b'1,"a,b","line1\nline2",7,-5.25\r\n')
                f.write(b'2,"a,b","",7,-0.05\n')
                f.write(b'3,"say ""hi""","x",8,0.00\r\n')
                f.write(b'4,plain,"y",999,12.34\n')
            self.compare("c", d)

    def test_d_boundary_parallel_zero_unreachable(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = os.path.join(tmp, "in")
            os.makedirs(d)
            with open(os.path.join(d, "graph.txt"), "w", encoding="ascii") as f:
                f.write("5 7\n0 1 4\n0 1 2\n1 2 0\n2 3 5\n0 3 10\n4 0 1\n")
            with open(os.path.join(d, "queries.txt"), "w", encoding="ascii") as f:
                f.write("0 3\n0 4\n4 3\n3 0\n0 0\n")
            self.compare("d", d)


if __name__ == "__main__":
    unittest.main()
