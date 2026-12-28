# Four-language toolchain (Perl / SWI-Prolog / Algol 68 Genie / Tcl)

> Practice-repo asset only. **Never** copy any file here into the 2027 car repository
> (`cqzyl/speed-demon-2-car`) before the 2027-01-29 15:00 UTC kickoff: the car repo
> may hold setup files only, or the car gets no runs.
> Baseline: 2026-12-27 22:30 (GMT+8). **All 20 CI gates PASS** (run `52122570743`, commit `5a50e58`).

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
| `lang/{perl,tcl,prolog,algol68}/c_*` | Track C (Join) ports: byte-level hostile CSV parsing (BOM, CRLF/LF, `""`, bare LF in quoted fields), hash join on `regions.csv`, exact integer cents, UTF-8 byte lengths |
| `lang/{perl,tcl,prolog,algol68}/d_*` | Track D (Traverse) ports: forward-star adjacency + per-query Dijkstra with binary heap and generation-stamped distances (`LONG INT` in Algol 68) |
| `lang/{tcl/smoke.tcl,prolog/smoke.pl,algol68/smoke.a68}` | Runtime smoke programs for the four-language matrix |
| `.github/workflows/toolchain.yml` | CI: 4 runtime smoke jobs + 4 byte-exact gates per track (A/B/C/D) = **20 jobs** |

## Verified (real receipts, 2026-12-27)

All four Track A ports and all four Track B ports produce output **byte-identical**
to the official naive reference on seed-1 tiny and seed-1 sample:

- Track A tiny sha256 `c24fa507c963eaeac9224fd8435019b4f4e8c002ece7e32f316681a3957eb92f`
- Track A sample sha256 `ca6311bbeb536fa55d85265bf6fd3d24cc9586f13de1ac73bd2a23ac3893aac3`
  (equals the seed-1 sample baseline captured with the official `check.py`
  board-equivalent run, run `51954425899`)
- Track B tiny sha256 `dcdad7cedfc07eb66ecced1861cc91d9017e004c56cbe4f38e9413b62b17ff70`
- Track B sample sha256 `eeeec1e9319da98a6f3c664c78f93e7078fd603c25c2bb3027174e81e3638a8f`
- Track C tiny sha256 `e4e43bc39920e9d446c3fcd700fdd35b3959e9495c6aaa738491df38a1aed733`
- Track C sample sha256 `9035fed36823232dd41ae2d1b9d6d21aa7c73f49d8e95647e953a89d5ebe9a66`
- Track D tiny sha256 `ecaca77d3221fe3928109da36480cfdb39f288f2e57ecbc61d3d7706d5cb4bd5`
- Track D sample sha256 `a4c76ed030bc7e365db33191f6cf74708fba7f25eb48d64c8c4279f2e57046a0`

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
| `52102440727` | `67b490c` | 19/20 | 19 gates byte-exact; `prolog-track-c` pending (slow per-byte CSV scanner) |
| **`52122570743`** | **`5a50e58`** | **20/20 PASS** | **All 4 smoke + all 4 languages × 4 tracks (A/B/C/D), seed-1 tiny + sample byte-exact** |
| **`52127870457`** | **`0cb5117`** | **22/22 PASS** | **20 gates + `compliance-audit` + `prolog-pure-track-c` (foreign-library-free pure Prolog Track C, tiny+sample byte-exact)** |
| SWI-Prolog Track C runtime (pure, current) | `0cb5117` | 0.15 s tiny / 7.41 s sample | 1,000 / 332,000 records, 54,566 / 19,846,456 bytes (only `library(assoc)`, O(1)-stack deterministic byte scanner) |
| SWI-Prolog Track C runtime (PCRE, historical) | `5a50e58` | 0.13 s tiny / 6.33 s sample | `library(pcre)` + `re_foldl`, CAP_STRING — retired due to official foreign-library ban |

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
- **SWI-Prolog Track C (2026-12-27, final PCRE2 design)**: `library(assoc)` has
  no `assoc_size/2` on ubuntu-24.04's swipl — derive count from
  `assoc_to_list/2` + `length/2`. Output must be opened with `[encoding(octet)]`:
  octet input represents bytes as code points 0..255, and UTF-8 encoding on
  output would double-encode them. Hostile CSV has a **BOM at the file start AND
  mid-stream BOMs** (seed-1 tiny has 6 before records 30/585/813/878/1033/1168;
  sample has 84) → strip BOM at every record start, skip only the first header
  line. The final parser compiles a 5-field CSV record regex with
  `library(pcre)` and drives it with **`re_foldl/6`** (single C-level match loop
  over the 19.8 MB subject, 6.33 s for 332,000 records). Key pitfalls:
  (1) `re_compile` must use **`capture_type(string)`**, not `range`: `pcre4pl.c`'s
  `CAP_RANGE` calls `bytep_to_charp` for all 11 capture groups in descending
  order, resetting its byte→char cache and rescanning from the buffer start on
  every group — quadratic (>10 min on sample); `CAP_STRING` uses
  `PL_put_chars(REP_UTF8|PL_STRING)` on the byte slice directly.
  (2) `start(From)` and `capture_type(range)` are 0-based while `string_code/3`
  and `skip_header/4` here are 1-based; `format('~w', [String])` quotes strings,
  so build the pattern with `atomics_to_string/3`.
  (3) Unmatched `CAP_STRING` groups are `""`; a matched **non-empty** quoted
  group (`Q \== ""`) is unescaped with a deterministic code-list pass
  `[34,34|T] -> [34|R]` (earlier `sub_string/5` + `split_string/4` silently
  failed to unescape `""`, overcounting name/note bytes by exactly the number
  of decoded quotes). An empty quoted field and an empty unquoted field both
  yield `""`.
  (4) **`nb_setarg/3` copies the inserted value**: storing a fresh `agg(...)`
  compound in `CtryTbl` and then mutating the local `Acc0` loses the first
  record of every country — fetch the stored compound back via `arg/3` before
  `nb_setarg` updates.
  (5) `sub_string(S, 3, _, _, Out)` leaves a choicepoint; `number_string/2`
  backtracks into it and accepts the 1-character prefix (first digit) of
  BOM-prefixed IDs → use exact `sub_string(S, 3, RestLen, 0, Out)`.
  (6) `parse_cents/2` needs a cut after `append/3` to avoid retaining one
  choicepoint per record. Distinct names use a 2^20-bucket `term_hash/2` +
  `nb_setarg/3` chain array; per-country accumulators use a 2^16-bucket array.
- **SWI-Prolog Track D**: `nb_setarg/3` mutable compounds (`functor/3` arrays)
  hold forward-star adjacency, generation-stamped distances and the binary heap.
  The base clause `loop(HN0, ..., Ans, Ans) :- HN0 =< 0, !.` **unifies** the
  incoming placeholder with the answer, so recursive calls must pass `-1` (not
  `0`) for unreachable targets. Heap capacity `M + 1` suffices because each node
  settles once and each edge is relaxed at most once per query.
- **Track C/D ports (Perl / Tcl / Algol 68)**: read CSV in raw/binary mode;
  Perl regex `\G` cursor scan, Tcl `regexp -start -indices` with empty-field
  cursor guard, Algol 68 single CHAR name pool + rolling hash + exact char
  comparison + logical record reconstruction across bare LF (and `lf := REPR 10`,
  not `"\n"` which is 2 bytes on win32). Track D uses `LONG INT` in Algol 68
  (32-bit `INT` cannot hold 4,294,967,295), `nb_setarg/3` mutable arrays in
  Prolog, and 0-based edge indices in forward-star adjacency with 1-based heap
  / edge storage.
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
- Five start lights, 01-27 final rules, race results and prize payout remain
  unverified.
- All 20 gates use stock distro packages on ubuntu-24.04 with seed-1 tiny and
  sample only (Track B 25,000 docs / 5,000 queries; Track C 19.8 MB / 332k
  records; Track D 174,051 nodes / 500,000 edges / 200 queries); full-scale
  memory bounds and runtime speed on the 2027 pinned images are unmeasured.
  **20/20 gates pass tiny+sample byte-exact** (run `52122570743` / commit
  `5a50e58`); **all 20 gates now also pass foreign-library-free** after the
  pure-Prolog Track C replacement (run `52127870457` / commit `0cb5117`,
  22/22 with the parallel pure gate; SWI-Prolog Track C sample 7.41 s).
- **Compliance risk RESOLVED (found 2026-12-27 21:12, closed 23:13)**: official
  2027 rules state `Prolog: SWI-Prolog. Banned: other Prologs, foreign libraries`.
  The former `library(pcre)` (`pcre4pl.so`) implementation was retired;
  `lang/prolog/c_join.pl` is now a pure-Prolog, single-pass, deterministic
  byte scanner loading only `library(assoc)`. Key traps fixed: unquoted fields
  must leave the comma in `Rest` for uniform `expect_comma/2` handling (double
  consumption shifted fields from record 29), and every predicate on the scan
  path must cut choicepoints so `parse_records/8` gets O(1)-stack LCO
  (otherwise the 1.0 Gb stack limit is hit at ~174k records; `stack_limit` also
  raised to 2 Gb as headroom). 01-27 reconciliation still needs to re-baseline
  on the official pinned images, but no known foreign-library violation remains.
- **Static compliance guard (added 2026-12-27 22:33)**: `tools/check_foreign_libs.py`
  scans all `lang/**` entries for banned library/FFI references (strips comments,
  preserves line numbers; `--strict` exits 2 on any BLOCKER) and runs as the
  advisory `compliance-audit` CI job (`::warning::`, does not turn the 20/20
  byte-exact gates red). First local run: `files=19 clean=18 blockers=1 review=1`
  — sole blocker `lang/prolog/c_join.pl:14 library(pcre)`, exactly matching the
  rule-drift finding. Re-run on 01-27 against the official pinned images and
  final allowlist; this guard is a pre-flight aid, not an authoritative ruling.
  First CI dispatch (`52124669328`, commit `ee02d88`) failed the advisory job
  because `.out/` is not in a fresh checkout; fixed by `mkdir -p .out` in commit
  `07f87c7`. CI run **`52125401961` 21/21 jobs success** (20 byte-exact /
  smoke gates + advisory `compliance-audit`), with the advisory job emitting one
  `::warning::` for `lang/prolog/c_join.pl:14 library(pcre)` at that commit.
  After the pure-Prolog replacement, local audit reads
  `files=19 clean=19 blockers=0 review=0` and `--strict` exits 0.

## Race-code hygiene + Dockerfile static preflight (2026-12-27 23:28–23:39)

- **`tools/render_dockerfile.py`**: template + static build-ban preflight for the
  01-30 Dockerfile (modes `--self-test`, `--check`, `--render`). `FROM` must be
  `@sha256:<64 hex>` pinned; 11 injected ban patterns (syntax directive, ADD
  remote/git, COPY --from, RUN --network/--security/--device, cache/secret/ssh
  mount, ONBUILD) are all detected. Local:
  `RENDER_DOCKERFILE_SELF_TEST_PASS checks=15 injections=11`; starter
  `reference/Dockerfile` and `track-*/Dockerfile` → `issues=0`. Added to the
  `compliance-audit` CI job; run **`52130303852` / `8167638` 21/21 PASS**. No
  2027 FROM digest is guessed or written before the 01-27 allowlist.
- **Normal-path diagnostics removed** from `lang/prolog/c_join.pl` (timers,
  `length/2` over the 19.8 MB code list, 25k-record progress stderr),
  `lang/prolog/d_traverse.pl` (graph/query/answer stats) and
  `lang/algol68/b_index.a68` (`::warning::STAGE` stdout noise; `sweep heap`
  retained). Error-path diagnostics remain. CI **`52131053313` / `a9fc836`
  21/21 PASS**, byte-exact sha256 baselines unchanged.

- **Race-window API push fallback** (`tools/api_push_fallback.py`, mirrored from
  `speed-demon-ii/race-kit/`): git pushes to `github.com:443` intermittently fail
  on this host while `api.github.com` remains reachable. `--mode single` performs
  one atomic Git Data API commit (create tree -> commit -> non-force ref update),
  so a fallback push still counts as one valid push for fuel/speed. Token comes
  from `git credential fill` and is never printed; proxy env vars are stripped.
  Safety guard refuses `cqzyl/speed-demon-2-car` unless `--allow-car --guard-ok`
  AND UTC >= 2027-01-29 15:00 (Beijing 23:00) pre-race zero-code red line.

## Next

1. 2027-01-27: reconcile runtimes/rules with the published harness, re-baseline on
   the official images, then tune performance/memory against full-scale inputs.
2. Keep all practice code out of the 2027 car repo until the 01-29 15:00 UTC
   kickoff (zero-race-code history red line).
