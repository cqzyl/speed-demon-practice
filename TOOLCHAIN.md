# Four-language toolchain (Perl / SWI-Prolog / Algol 68 Genie / Tcl)

> Practice-repo asset only. **Never** copy any file here into the 2027 car repository
> (`cqzyl/speed-demon-2-car`) before the 2027-01-29 15:00 UTC kickoff: the car repo
> may hold setup files only, or the car gets no runs.
> Baseline: 2026-12-27 17:12 (GMT+8).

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
| `lang/prolog/b_index.pl` | Track B in ISO SWI-Prolog (inverted postings + `ordsets` boolean merge + exact phrase scan) |
| `lang/algol68/a_ingest.a68` | Track A in Algol 68 Genie (integer-index rank tables + in-place heapsort, `LONG INT` latencies) |
| `lang/algol68/b_index.a68` | Track B in Algol 68 Genie (31-bit rolling hash + INT code pool, single fixed CHAR corpus with offsets, two-pass postings, explicit `sweep heap`) |
| `lang/{tcl/smoke.tcl,prolog/smoke.pl,algol68/smoke.a68}` | Runtime smoke programs for the four-language matrix |
| `.github/workflows/toolchain.yml` | CI: 4 runtime smoke jobs + 4 byte-exact Track A gates vs `reference/a_ingest.py` + 4 byte-exact Track B gates vs `track-b/b_index.py` |

## Verified (real receipts, 2026-12-27)

All four Track A ports and all four Track B ports produce output **byte-identical**
to the official naive reference on seed-1 tiny and seed-1 sample:

- Track A tiny sha256 `c24fa507c963eaeac9224fd8435019b4f4e8c002ece7e32f316681a3957eb92f`
- Track A sample sha256 `ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3`
  (equals the seed-1 sample baseline captured with the official `check.py`
  board-equivalent run, run `51954425899`)
- Track B tiny sha256 `dcdad7cedfc07eb66ecced1861cc91d9017e004c56cbe4f38e9413b62b17ff70`
- Track B sample sha256 `eeeec1e9319da98a6f3c664c78f93e7078fd603c25c2bb3027174e81e3638a8f`

| CI run | Commit | Result | Gates passing |
|---|---|---|---|
| `52047252016` | `8819724` | 5/5 PASS | `perl-track-a` + 4 smoke |
| `52052186239` | `7c0f645` | 6/6 PASS | `perl-track-a`, `tcl-track-a` + 4 smoke |
| `52053421183` | `9e55570` | 7/7 PASS | `perl/tcl/prolog-track-a` + 4 smoke |
| `52055223657` | `e5a6288` | 8/8 PASS | `perl/tcl/prolog/algol68-track-a` + 4 smoke |
| `52055755395` | `e71dc2f` | 9/9 PASS | `perl-track-b` + 4 Track A gates + 4 smoke |
| `52057594720` | `46a9f5c` | 10/10 PASS | `perl/tcl-track-b` + 4 Track A gates + 4 smoke |
| `52067287893` | — | 11/11 PASS | `prolog-track-b` + 10 prior jobs |
| **`52085888002`** | **`f4b184c`** | **12/12 PASS** | **`algol68-track-b` + `prolog/perl/tcl-track-b` + 4 Track A gates + 4 smoke** |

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
- **Algol 68 Genie Track B / Ubuntu `a68g` memory (2026-12-27)**: a68g's GC is
  conservative (`insufficient memory` at ~20,000 docs even with `--heap 512M`).
  Fixes that made ubuntu-24.04 byte-exact on seed-1 sample: (1) avoid 25,000
  per-document `STRING` handles — hold all doc bytes in ONE fixed `[1 : maxcorp] CHAR`
  row with `doff`/`dlen` INT offsets and index it directly; (2) keep query words as
  `(offset, length)` spans into the query line, no per-word `STRING` slices;
  (3) intern tokens by 31-bit rolling hash + exact `INT pool` compare instead of
  378k `STRING` handles; (4) build postings in a second pass with O(1) `tseen`
  stamps instead of a `docterms` array; (5) call `sweep heap` every 5,000
  docs / 1,000 queries; (6) CI flags `--heap 1G --handles 512M --frame 64M
  --stack 64M`. Bounds for seed-1 sample: `maxterms=400000`, `maxpost=3600000`,
  `maxpool=4500000`, `maxcorp=28000000`. Also: declaration cannot follow a
  labeled unit (wrap in `BEGIN ... END`), `INT llen = ..., tab := 0;` mixes
  identity and variable declarations (split them), and `# ... #` comments must
  close on the same line.
- **SWI-Prolog Track B**: deterministic accumulator tokenizer (avoids empty
  buffer becoming a token when a separator ends the line) and proper difference
  list closure (`read_docs(DocsIn, 0, Pairs, [])`) before `keysort/2`.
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
- Tracks C/D in **all four languages** are not started; five start lights,
  01-27 final rules, race results and prize payout remain unverified.
- 12/12 CI gates use stock distro packages on ubuntu-24.04 with seed-1 tiny and
  sample only (25,000 docs / 5,000 queries on Track B); full-scale (250,000 docs)
  memory bounds and runtime speed on the 2027 pinned images are unmeasured.

## Next

1. 2027-01-27: reconcile runtimes/rules with the published harness, re-baseline on
   the official images, then port Tracks C/D and tune performance/memory.
2. Keep all practice code out of the 2027 car repo until the 01-29 15:00 UTC
   kickoff (zero-race-code history red line).
