#!/usr/bin/env python3
"""Per-implementation performance probe for the Speed Demon II practice ports.

Why this exists
---------------
The 2027 scoring formula is three-dimensional (Time / peak memory / code bytes)
and the official harness runs the `full` scale (Track A: 3.1M lines, Track B:
254 MB corpus + 50k queries, Track C: ~200 MB CSV, Track D: full graph), with a
memory ceiling and timeout_s = 10x the box-calibrated reference.  Until now the
practice repo only proved *correctness* (byte-exact sha256 gates); it carried no
measured T (wall seconds) or M (peak RSS) for our own ports, so language/track
choices and "will it even finish / fit in memory" were guesses.

This probe measures, per (language, track, scale):
  * wall seconds of the program itself (dataset generation excluded),
  * peak RSS in MB (GNU time `Maximum resident set size`),
  * output sha256 (so the number is attached to a known-good output),
  * code bytes of the track file and of the whole language column.

It is a PROXY, not the official score: runtime is the ubuntu-24.04 distro
package, not the 2027-01-27 source-built pin image, and the reference is not
re-run here.  Recorded numbers are for relative comparison and early risk
detection (OOM / timeout), never as an official figure.

Usage (inside CI, after the runtime is installed):
  python3 tools/perf_probe.py --lang perl --scale sample
  python3 tools/perf_probe.py --lang algol68 --tracks a --scale full
Exit code is 0 as long as the probe itself ran; individual failures are
reported in the table (status column) so one slow port does not hide the rest.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

TRACKS = {
    "a": {"gen": "generators/a_ingest.py", "out": "summary.txt",
          "perl": "lang/perl/a_ingest.pl", "tcl": "lang/tcl/a_ingest.tcl",
          "prolog": "lang/prolog/a_ingest.pl", "algol68": "lang/algol68/a_ingest.a68"},
    "b": {"gen": "generators/b_index.py", "out": "results.txt",
          "perl": "lang/perl/b_index.pl", "tcl": "lang/tcl/b_index.tcl",
          "prolog": "lang/prolog/b_index.pl", "algol68": "lang/algol68/b_index.a68"},
    "c": {"gen": "generators/c_join.py", "out": "aggregates.txt",
          "perl": "lang/perl/c_join.pl", "tcl": "lang/tcl/c_join.tcl",
          "prolog": "lang/prolog/c_join.pl", "algol68": "lang/algol68/c_join.a68"},
    "d": {"gen": "generators/d_traverse.py", "out": "distances.txt",
          "perl": "lang/perl/d_traverse.pl", "tcl": "lang/tcl/d_traverse.tcl",
          "prolog": "lang/prolog/d_traverse.pl", "algol68": "lang/algol68/d_traverse.a68"},
}

LANG_FILES = {
    "perl": ["a_ingest.pl", "b_index.pl", "c_join.pl", "d_traverse.pl"],
    "tcl": ["a_ingest.tcl", "b_index.tcl", "c_join.tcl", "d_traverse.tcl"],
    "prolog": ["a_ingest.pl", "b_index.pl", "c_join.pl", "d_traverse.pl"],
    "algol68": ["a_ingest.a68", "b_index.a68", "c_join.a68", "d_traverse.a68"],
}

# Memory flags must mirror .github/workflows/toolchain.yml exactly, otherwise the
# probe would measure a different program than the gated one.
A68_FLAGS = {
    "a": ["--heap", "512M"],
    "b": ["--heap", "1G", "--handles", "512M", "--frame", "64M", "--stack", "64M"],
    "c": ["--heap", "1G", "--handles", "512M", "--frame", "64M", "--stack", "64M"],
    "d": ["--heap", "1G", "--handles", "512M", "--frame", "64M", "--stack", "64M"],
}


def build_cmd(lang: str, track: str, data: Path, out: Path):
    """Return (argv, stdin_bytes or None). Mirrors the CI gate invocations."""
    src = TRACKS[track][lang]
    if lang == "perl":
        return ["perl", src, str(data), str(out)], None
    if lang == "tcl":
        return ["tclsh", src, str(data), str(out)], None
    if lang == "prolog":
        q = [] if track == "b" else ["-q"]
        return ["swipl", *q, "-f", src, "-g", "main", "-t", "halt", "--",
                str(data), str(out)], None
    if lang == "algol68":
        return ["a68g", *A68_FLAGS[track], src], f"{data} {out}\n".encode()
    raise SystemExit(f"unknown lang {lang}")


TIME_RE = re.compile(r"Elapsed \(wall clock\) time.*?:\s*([0-9:.]+)")
RSS_RE = re.compile(r"Maximum resident set size \(kbytes\):\s*(\d+)")


def parse_gnu_time(text: str):
    wall = None
    m = TIME_RE.search(text)
    if m:
        parts = [float(p) for p in m.group(1).split(":")]
        wall = sum(p * 60 ** i for i, p in enumerate(reversed(parts)))
    rss_kb = None
    m = RSS_RE.search(text)
    if m:
        rss_kb = int(m.group(1))
    return wall, rss_kb


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--lang", required=True, choices=sorted(LANG_FILES))
    ap.add_argument("--tracks", default="a,b,c,d")
    ap.add_argument("--scale", default="sample", choices=["tiny", "sample", "full"])
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=3600)
    ap.add_argument("--json", default="")
    args = ap.parse_args()

    tracks = [t.strip() for t in args.tracks.split(",") if t.strip()]
    rows = []
    for track in tracks:
        data = ROOT / ".data" / track / f"{args.scale}-seed{args.seed}"
        out = ROOT / ".out" / "perf" / f"{args.lang}_{track}_{args.scale}"
        if out.exists():
            shutil.rmtree(out)
        out.mkdir(parents=True, exist_ok=True)
        if not data.exists():
            gen = [sys.executable, TRACKS[track]["gen"], "--seed", str(args.seed),
                   "--scale", args.scale, "--out", str(data)]
            g = subprocess.run(gen, cwd=ROOT, capture_output=True, text=True)
            if g.returncode != 0:
                rows.append({"lang": args.lang, "track": track, "scale": args.scale,
                             "status": "GEN_FAIL", "detail": g.stderr[-400:]})
                continue

        argv, stdin = build_cmd(args.lang, track, data, out)
        if args.lang == "algol68":
            # a68g opens an existing channel for its output; the CI gates pre-create
            # the file with `: > out/<file>` for the same reason.
            (out / TRACKS[track]["out"]).touch()
        tf = out.parent / f"{args.lang}_{track}_{args.scale}.time"
        if tf.exists():
            tf.unlink()
        wrapped = ["/usr/bin/time", "-v", "-o", str(tf), *argv]
        t0 = time.monotonic()
        try:
            p = subprocess.run(wrapped, cwd=ROOT, input=stdin, capture_output=True,
                               timeout=args.timeout)
            rc, timed_out = p.returncode, False
            # Some runtimes (notably a68g) write fatal errors to stdout, not stderr.
            tail = ("[stdout] " + p.stdout.decode("utf-8", "replace")[-300:] +
                    " [stderr] " + p.stderr.decode("utf-8", "replace")[-300:])
        except subprocess.TimeoutExpired as e:
            rc, timed_out = -9, True
            tail = ("[stdout] " + (e.stdout or b"").decode("utf-8", "replace")[-300:] +
                    " [stderr] " + (e.stderr or b"").decode("utf-8", "replace")[-300:])
        py_wall = time.monotonic() - t0

        wall = rss_mb = None
        if tf.exists():
            wall, rss_kb = parse_gnu_time(tf.read_text(errors="replace"))
            rss_mb = round(rss_kb / 1024.0, 1) if rss_kb is not None else None

        code_bytes = (ROOT / TRACKS[track][args.lang]).stat().st_size
        lang_bytes = sum((ROOT / "lang" / args.lang / f).stat().st_size
                         for f in LANG_FILES[args.lang])
        row = {
            "lang": args.lang, "track": track, "scale": args.scale,
            "status": "OK" if (rc == 0 and not timed_out) else
                      ("TIMEOUT" if timed_out else f"FAIL(rc={rc})"),
            "wall_s": round(wall, 2) if wall is not None else round(py_wall, 2),
            "rss_mb": rss_mb,
            "code_bytes_track": code_bytes,
            "code_bytes_lang_total": lang_bytes,
        }
        if row["status"] == "OK":
            outp = out / TRACKS[track]["out"]
            if outp.exists():
                row["output_sha256"] = sha256_file(outp)
            else:
                row["status"] = "OK_NO_OUTPUT"
        else:
            row["detail"] = tail
        rows.append(row)
        print(json.dumps(row, ensure_ascii=False), flush=True)

    # Human-readable summary (also appended to the GitHub job summary when present)
    lines = ["| lang | track | scale | status | wall s | peak RSS MB | code B (file) | code B (lang) |",
             "|---|---|---|---|---|---|---|---|"]
    for r in rows:
        lines.append("| {} | {} | {} | {} | {} | {} | {} | {} |".format(
            r.get("lang", "-"), r.get("track", "-"), r.get("scale", "-"),
            r.get("status", "-"),
            r["wall_s"] if r.get("wall_s") is not None else "-",
            r["rss_mb"] if r.get("rss_mb") is not None else "-",
            r.get("code_bytes_track", "-"), r.get("code_bytes_lang_total", "-")))
    md = "\n".join(lines) + "\n"
    print("\n" + md)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"\n### perf probe — {args.lang} @ {args.scale}\n\n{md}")
    if args.json:
        Path(args.json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.json).write_text(json.dumps(rows, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
