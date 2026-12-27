# Four-language toolchain (Perl / SWI-Prolog / Algol 68 Genie / Tcl)

> Practice-repo asset only. **Never** copy any file here into the 2027 car repository
> (`cqzyl/speed-demon-2-car`) before the 2027-01-29 15:00 UTC kickoff: the car repo
> may hold setup files only, or the car gets no runs.
> Baseline: 2026-12-27 12:15 (GMT+8).

## Why

Speed Demon II allows 36 languages, and its Underdog prize ($100) needs all four
tracks in 10 specific languages, four of them ours for S1: **Perl, Tcl, SWI-Prolog,
Algol 68 Genie**. The official race images for all 36 languages are built from source
and published only on **2027-01-27**. This directory removes the "first run happens
during the race" risk ahead of that date.

## What is here

| Path | What it is |
|---|---|
| `lang/perl/a_ingest.pl` | Track A (Ingest) in stock Perl (no XS, no C modules) |
| `lang/perl/b_index.pl` | Track B (Index) in stock Perl (inverted hash index + boolean left-to-right + exact phrase scan) |
| `lang/tcl/b_index.tcl` | Track B in stock Tcl (dict postings + `dict_intersect` + exact phrase scan) |
| `lang/tcl/a_ingest.tcl` | Track A in stock Tcl (core only; `\x01` composite key, `lsort -ascii`/`-integer`) |
| `lang/prolog/a_ingest.pl` | Track A in ISO SWI-Prolog (`keysort`/2 + `group_pairs_by_key`/2 + `msort`/2) |
| `lang/algol68/a_ingest.a68` | Track A in Algol 68 Genie (integer-index rank tables + in-place heapsort, `LONG INT` latencies) |
| `lang/{tcl/smoke.tcl,prolog/smoke.pl,algol68/smoke.a68}` | Runtime smoke programs for the four-language matrix |
| `.github/workflows/toolchain.yml` | CI: 4 runtime smoke jobs + 4 byte-exact Track A gates vs `reference/a_ingest.py` |

## Verified (real receipts, 2026-12-27)

All four Track A ports produce output **byte-identical** to the official naive
reference on seed-1 tiny and seed-1 sample:

- tiny sha256 `c24fa507c963eaeac9224fd8435019b4f4e8c002ece7e32f316681a3957eb92f`
- sample sha256 `ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3`
  (equals the seed-1 sample baseline captured with the official `check.py`
  board-equivalent run, run `51954425899`)

| CI run | Commit | Result | Gates passing |
|---|---|---|---|
| `52047252016` | `8819724` | 5/5 PASS | `perl-track-a` + 4 smoke |
| `52052186239` | `7c0f645` | 6/6 PASS | `perl-track-a`, `tcl-track-a` + 4 smoke |
| `52053421183` | `9e55570` | 7/7 PASS | `perl/tcl/prolog-track-a` + 4 smoke |
| `52055223657` | `e5a6288` | 8/8 PASS | `perl/tcl/prolog/algol68-track-a` + 4 smoke |
| `52055755395` | `e71dc2f` | 9/9 PASS | `perl-track-b` (tiny `dcdad7ce…`, sample `eeeec1e9…`) + 4 Track A gates + 4 smoke |
| **`52057594720`** | **`46a9f5c`** | **10/10 PASS** | **`perl-track-b` + `tcl-track-b` + 4 Track A gates + 4 smoke** |

- `algol68-track-a` job wall time ≈96 s on ubuntu-24.04 (includes 32 s data
  generation + reference run + tiny/sample a68g runs); pure runtime not separately
  measured.
- Perl Track B local (Git Perl 5.36 `D:/development/Git/usr/bin/perl.exe`):
  tiny and sample byte-identical to `track-b/b_index.py`; sample ≈15.6 s.
- **Local receipts** (Windows, no Docker): Git Perl 5.36 sample ≈1.5 s; official
  WIN32 `a68g` 2.8.4 (workspace-local `_tools/`, not system-installed) ran seed-1
  sample (310,000 lines) in ≈193 s with byte-identical normalized output
  (win32 transput emits CRLF; CI Linux emits LF, which is what the gates check).

### Implementation lessons (avoid repeating)

- **Algol 68 Genie**: `# ... #` comments must be closed on the same line; Algol 68
  `AND` does **not** short-circuit (use nested `IF` for bounds-guarded loops);
  `INT` is 32-bit signed on 2.8 win32 while sample latencies reach 4,294,967,295 →
  use `LONG INT` for latency/percentiles/ppm; `ABS "0"` is an array, not a CHAR →
  subtract ASCII `48`; `open(f, path, stand out channel)` does **not** create a
  missing file → CI pre-creates empty `summary.txt` with `: >`; storing one
  `STRING` key per row hits the 32-bit heap limit → store 4 INTs per row plus
  ≤4096-entry hour/endpoint dictionaries and rank them once (72 hours, 1842
  endpoints in seed-1 sample).
- **GitHub connectivity**: git and curl see different rotating GitHub Azure IPs;
  `env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy` + retry usually
  finds a reachable IP; job logs API requires admin (403), so workflow failures
  now emit `::error::` annotations that are readable via the public check-runs API.

## Not verified / honest gaps

- 2027 race images are **pinned, built from source, from-scratch** images published
  2027-01-27. The distro packages installed here are stand-ins to prove the language
  code and I/O work — not the race runtimes and not the race timing baseline.
- No Tcl or SWI-Prolog interpreter exists on this Windows host; their byte-exact
  evidence is from the ubuntu-24.04 CI jobs above.
- No memory or timing baseline on the 2027 official images; no `check.py` container
  run for these languages yet (2026 allowlist has no image for them; Dockerfile +
  `check.py` re-run deferred to 01-27 with the official images).
- Tracks B/C/D in SWI-Prolog and Algol 68 are not started, and Tracks C/D in
  Perl/Tcl are not started; five start lights, 01-27 final rules, race results and
  prize payout remain unverified.

## Next

1. Port **Track B (Index)** to SWI-Prolog and Algol 68 Genie, reusing the
   tiny+sample byte-exact gate pattern against `track-b/b_index.py` (baselines
   `dcdad7ce…` / `eeeec1e9…`).
2. 2027-01-27: reconcile runtimes/rules with the published harness, re-baseline on
   the official images, then finish Tracks C/D and performance/memory tuning.
