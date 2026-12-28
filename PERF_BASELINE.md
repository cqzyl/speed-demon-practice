# Performance baseline (proxy): wall time, peak RSS, code bytes

> Measured 2026-12-28 on stock `ubuntu-24.04` GitHub runners with distro packages
> (`perl`, `tcl`, `swi-prolog-nox`, `algol68g`) by `tools/perf_probe.py`
> (`.github/workflows/perf.yml`, run `52201413570`, commit `5925faf`).
> **This is a proxy, not an official score.** The official 2027-01-27 images are
> source-built pin images; the official harness runs `full` scale and its own
> box-calibrated reference. Numbers here are single-run, seed-1 `sample`, and are
> used only for relative comparison and early OOM / timeout risk detection.

## seed-1 sample (A: 310,000 lines, B: 61,000 docs, C: 33,200 records, D: sample graph)

| lang | A wall s / RSS MB | B wall s / RSS MB | C wall s / RSS MB | D wall s / RSS MB | lang code bytes |
|---|---|---|---|---|---|
| perl | **0.64 / 37.3** | **7.84 / 317.7** | **2.16 / 96.7** | 19.80 / **129.8** | **12,181** |
| tcl | 1.04 / 72.4 | 19.74 / 705.8 | 4.35 / 224.9 | 62.09 / 396.4 | 16,942 |
| prolog | 1.76 / 184.0 | 22.13 / 1,341.8 | 7.23 / 2,120.8 | **18.27** / 152.1 | 25,116 |
| algol68 | 57.09 / 104.7 | 168.48 / 1,210.4 | 59.98 / 1,335.4 | 60.76 / 652.8 | 33,792 |

Output sha256 matched the gate baselines (A `ca6311bb…`, B `eeeec1e9…`,
C `9035fed3…`, D `a4c76ed0…`), so the timings belong to byte-exact outputs.

Known defect of that first run: algol68 rows A and B reported `OK_NO_OUTPUT`
because the probe did not pre-create the output file a68g needs (the CI gates do
`… : > .out/a68_sample/summary.txt`). Wall/RSS remain valid; the output hash is
missing for those two cells only. Fixed in `85956cf` (probe touches the output
file for algol68); the byte-exactness of those two cells is covered by the gates.

## What the numbers say (before the full-scale run returns)

* Perl is the only column that is fastest-or-near-fastest on every track, uses
  the least memory on every track, and ships the fewest code bytes.
* Extrapolating RSS by dataset size (x10 to `full`) is rough, but it already
  predicts several cells above a 4 GB ceiling and Algol 68 far past any plausible
  `timeout_s = 10x reference`: prolog B/C and algol68 B/C/D are the obvious
  failure candidates, tcl B/D and perl B are the borderline ones.
* Consequence for the race plan: tiny/sample correctness gates do not prove the
  port survives `full`. The four-language UDG/Grand-Chelem spread should not be
  assumed viable until each cell passes a `full` run; a Perl-only four-track
  submission (CLS / SEC / code-size) is the memory- and time-safe core.
* The authoritative check is `workflow_dispatch` `perf.yml` with `scale=full`
  (run `52201985519`, started 2026-12-28 09:24 Beijing) — results are appended
  here once the job finishes.
