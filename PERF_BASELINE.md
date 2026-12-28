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

## full-scale run (`52201985519`, seed-1 `full`) — the decisive result

| port | result | wall s | peak RSS MB |
|---|---|---|---|
| perl A | OK | 3.15 | 144.8 |
| perl B | OK | **552.65** | 2,386.0 |
| perl C | OK | 13.94 | 438.1 |
| perl D | OK | 219.28 | 1,251.7 |
| prolog A | FAIL rc=2 (stack limit) | 9.01 | 1,836.2 |
| prolog B | FAIL rc=2 (stack limit in `read_docs`) | 35.64 | 2,040.5 |
| prolog C | FAIL rc=1 (stack limit, 2 GB set) | 7.57 | 688.6 |
| prolog D | OK | 257.17 | 917.0 |
| algol68 A–D | FAIL rc=1 (D 0.33 s = output not pre-created that run; A 47.6 s / C 175.8 s runtime/heap error, message on stdout not captured) | — | — |
| tcl A | OK | 9.73 | 283.4 |
| tcl B | OK | 528.37 | **5,303.3** |
| tcl C | OK | 52.88 | 1,308.3 |
| tcl D | OK | **997.50** | 3,958.5 |

Perl is the only language that completed all four tracks at `full` within the
4 GB ceiling: Tcl also completed all four, but B peaked at 5.30 GB and D took
997.5 s. But Perl B (552.7 s) and D (219.3 s) were an order of magnitude slower
than the A/C figures, and Track B's reference runs 27.2 s at `full` on an
M4 Pro — against `timeout_s = 10 x reference` those two tracks carried real
timeout risk. Track B was therefore the first optimisation target.

## Perl Track B optimisation (`916664d`, measured in run `52209949482`)

| version | wall s | peak RSS MB | code bytes (B / lang) | output sha256 |
|---|---|---|---|---|
| baseline (`lang/perl/b_index.pl`, nested hash-of-hashes) | 552.65 | 2,386.0 | ~3,900 / 12,181 | `f86973c210228141bcb6f1f1b10188ad2a9b65f71e7cd7cf4590b38de4e80927` |
| **v2 (`916664d`, packed postings -> bitset + C-level string bitwise bool + lookup-table accounting)** | **175.44** | **2,743.9** | **7,494 / 15,618** | `f86973c210228141bcb6f1f1b10188ad2a9b65f71e7cd7cf4590b38de4e80927` |

* **3.15x faster**, byte-exact full output (same sha256 as baseline and Tcl B),
  RSS +357.9 MB but still below the 4 GB ceiling; +3,437 code bytes (tradeoff:
  time safety over code-size points).
* Gate CI for `916664d`: **21/21 check-runs success**, `compliance-audit` 0 blockers.

## Perl Track D optimisation (`2b27853`, measured in run `52211190639`)

| version | wall s | peak RSS MB | code bytes (D / lang) | output sha256 |
|---|---|---|---|---|
| baseline (forward-star adjacency + per-query Dijkstra) | 219.28 | 1,251.7 | ~2,700 / 12,181 | `a23dbdf0a3e49cc8901310a9ee1dc6a9a569a85297b6da75c2a7002cb2ed277e` |
| **v2 (`2b27853`, bidirectional Dijkstra + forward/reverse CSR)** | **136.90** | **3,220.1** | **4,628 / 17,460** | `a23dbdf0a3e49cc8901310a9ee1dc6a9a569a85297b6da75c2a7002cb2ed277e` |

* **1.60x faster**, byte-exact full output (same sha256 as baseline, Tcl D and Prolog D),
  RSS +1,968.4 MB to 3,220.1 MB — still inside the **4 GB ceiling** (confirmed in
  `specs/b-index.md`), but with ~0.78 GB headroom; this trades the memory axis for
  the time axis. Code bytes +~1,900 (D) / +5,279 (Perl column total).
* Gate CI for `2b27853`: **21/21 check-runs success**, `compliance-audit` 0 blockers.
* Both optimisations are measured on distro `perl` in `ubuntu-24.04`, not the
  2027-01-27 source-built pin image; re-run `perf.yml` on the official images.

## Perl Track D v3 (`2a09f96`, measured in run `52301097957`)

Two-pass CSR build: pass 1 counts out/in degrees, pass 2 reads `graph.txt` again
and fills `@to/@wt/@rto/@rwt` directly, so the three `@eu/@ev/@ew` edge-tuple
arrays are never materialised (~3*m Perl scalars avoided). One extra sequential
read of the 120 MB graph file costs ~1 s.

| version | wall s | peak RSS MB | code bytes (D / lang) | output sha256 |
|---|---|---|---|---|
| v2 (`2b27853`, bidirectional + edge-tuple arrays) | **136.90** | 3,220.1 | 4,628 / 17,460 | `a23dbdf0a3e49cc8901310a9ee1dc6a9a569a85297b6da75c2a7002cb2ed277e` |
| **v3 (`2a09f96`, two-pass CSR)** | 155.72 | **2,186.4** | 4,752 / 17,584 | `a23dbdf0a3e49cc8901310a9ee1dc6a9a569a85297b6da75c2a7002cb2ed277e` |

* **−1,033.7 MB peak RSS (−32.1%)** for **+18.82 s (+13.7%)**; 4 GB ceiling
  headroom improves from ~0.78 GB to ~1.81 GB, and memory (a scored axis) drops
  materially. Byte-exact full output unchanged (same sha256 as all earlier D ports).
* Local tiny/sample byte-exact: `ecaca77d…` / `a4c76ed0…`; sample wall 42.075 s
  vs v2 42.446 s (Git Perl 5.36 on Windows).
* Gate CI for `2a09f96`: **21/21 check-runs success**, `compliance-audit` 0 blockers;
  full D probe job `161747915927` success.
* **A/B choice deferred to 01-27 official-image rebase**: v2 = time-optimal,
  v3 = memory/headroom-optimal; both are official-image unverified.

## What the numbers say

* Perl is the only column that is fastest-or-near-fastest on every track, uses
  the least memory on every track, and ships the fewest code bytes — and the
  only one that survives `full` on all four tracks today.
* tiny/sample correctness gates do not prove a port survives `full`: prolog
  A/B/C and algol68 A–D all pass every tiny+sample gate yet fail at `full`.
* Consequence for the race plan: the four-language UDG/Grand-Chelem spread
  should not be assumed viable until each cell passes a `full` run; a Perl-only
  four-track submission (CLS / SEC / code-size) is the memory- and time-safe
  core, with Perl B/D performance work as the next task.
