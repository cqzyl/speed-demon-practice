#!/usr/bin/env python3
"""L1 correctness gate: official reference vs optimized prototype (byte-exact).

    python3 -m unittest discover -s tests -v
"""
import hashlib
import importlib.util
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "reference"))
sys.path.insert(0, os.path.join(ROOT, "l1"))
import a_ingest as reference  # noqa: E402
import a_ingest_fast as fast  # noqa: E402


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


class TestTrackAPrototype(unittest.TestCase):
    def assert_same_as_reference(self, data_dir):
        with tempfile.TemporaryDirectory() as tmp:
            ref_out = os.path.join(tmp, "ref")
            fast_out = os.path.join(tmp, "fast")
            reference.main(data_dir, ref_out)
            fast.main(data_dir, fast_out)
            a = os.path.join(ref_out, "summary.txt")
            b = os.path.join(fast_out, "summary.txt")
            with open(a, "rb") as fa, open(b, "rb") as fb:
                self.assertEqual(fa.read(), fb.read())
            return sha256(a)

    def test_nearest_rank_percentile(self):
        values = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
        for p, expected in ((50, 50), (95, 100), (99, 100)):
            self.assertEqual(reference.percentile(values, p), expected)
            self.assertEqual(fast.percentile(values, p), expected)

    def test_generated_seed1_tiny(self):
        d = os.path.join(ROOT, ".data", "a", "tiny-seed1")
        if not os.path.isfile(os.path.join(d, "requests.log")):
            self.skipTest("tiny-seed1 data not generated")
        self.assert_same_as_reference(d)

    def test_generated_seed1_sample(self):
        d = os.path.join(ROOT, ".data", "a", "sample-seed1")
        if not os.path.isfile(os.path.join(d, "requests.log")):
            self.skipTest("sample-seed1 data not generated")
        digest = self.assert_same_as_reference(d)
        self.assertEqual(
            digest, "ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3"
        )

    def test_edge_cases_offset_status_boundaries(self):
        lines = [
            # non-Z offset: reference prints wall hour + literal Z
            "2026-11-01T00:15:00.000000+02:00 GET /a 499 100\n",
            "2026-11-01T00:15:00.500000+02:00 GET /a 500 200\n",
            "2026-11-01T00:15:00.900000+02:00 GET /a 599 300\n",
            "2026-11-01T00:15:00.900001+02:00 GET /a 600 400\n",
            "2026-10-30T18:00:00.000000Z GET /b 200 7\n",
        ]
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, "in"))
            with open(os.path.join(tmp, "in", "requests.log"), "w", encoding="utf-8", newline="\n") as f:
                f.writelines(lines)
            self.assert_same_as_reference(os.path.join(tmp, "in"))

    def test_generator_determinism_seed2_tiny(self):
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(
                [sys.executable, os.path.join(ROOT, "generators", "a_ingest.py"),
                 "--seed", "2", "--scale", "tiny", "--out", tmp],
                check=True, capture_output=True,
            )
            self.assert_same_as_reference(tmp)


if __name__ == "__main__":
    unittest.main()
