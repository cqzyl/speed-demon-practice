#!/usr/bin/env python3
"""Static audit for foreign-library / FFI usage in Speed Demon II language entries.

Official 2027 AI rules (as mirrored 2026-12-27):
  "Prolog: SWI-Prolog. Banned: other Prologs, foreign libraries."

This scanner is a *pre-flight compliance guard*, not a substitute for the
authoritative 01-27 official harness/allowlist reconciliation. It reports
every library/FFI reference under lang/ so risky entries can be rewritten
or reassigned before race code is pushed to the private car repo.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANG = ROOT / "lang"

# Pure-Prolog SWI libraries considered safe under a strict "no foreign libraries" reading.
PROLOG_PURE_LIBS = {
    "pairs", "lists", "ordsets", "assoc", "apply", "readutil", "charsio",
    "strings", "terms", "error", "sicstus", "when", "aggregate",
}

PATTERNS = {
    ".pl": [
        ("prolog_library", re.compile(r"\buse_module\s*\(\s*library\s*\(\s*([a-z0-9_]+)\s*\)\s*\)")),
        ("prolog_foreign_directive", re.compile(r"\b(?:use_foreign_library|load_foreign_library|use_foreign_module|foreign_module)\b")),
        ("prolog_ffi", re.compile(r"\b(?:pcre|ffi|clib|cpp|foreign)\b", re.I)),
    ],
    ".pm": [
        ("perl_dynamic_loader", re.compile(r"\b(?:XSLoader|DynaLoader|FFI::|Inline::|XS::)\b")),
        ("perl_xs_module", re.compile(r"\buse\s+[A-Za-z0-9_:]+::XS\b")),
    ],
    ".tcl": [
        ("tcl_load", re.compile(r"^\s*load\s+\S", re.M)),
        ("tcl_package", re.compile(r"\bpackage\s+require\s+([A-Za-z0-9_.:-]+)")),
    ],
    ".a68": [
        ("a68_foreign", re.compile(r"\b(?:foreign|load_library|dlopen)\b", re.I)),
    ],
}

TCL_CORE_PACKAGES = {"Tcl", "TclOO", "tcl::mathop", "tcl::unsupported"}


def strip_comments(text: str, suffix: str) -> str:
    """Blank comment regions while preserving line numbers (avoids prose false positives)."""
    blank = lambda m: "\n" * m.group(0).count("\n")
    if suffix == ".pl":
        text = re.sub(r"/\*.*?\*/", blank, text, flags=re.S)
        return re.sub(r"%[^\n]*", "", text)
    if suffix == ".a68":
        return re.sub(r"#[^\n]*#", blank, text)
    return re.sub(r"(?m)^\s*#[^\n]*", "", text)


def audit() -> dict:
    files = sorted(p for p in LANG.rglob("*") if p.is_file() and p.suffix in PATTERNS)
    findings = []
    clean = []
    seen = set()
    for path in files:
        text = strip_comments(path.read_text(encoding="utf-8", errors="replace"), path.suffix)
        rel = path.relative_to(ROOT).as_posix()
        hit = False
        for kind, rx in PATTERNS[path.suffix]:
            for m in rx.finditer(text):
                line = text.count("\n", 0, m.start()) + 1
                token = m.group(1) if m.lastindex else m.group(0)
                if kind == "prolog_library" and token in PROLOG_PURE_LIBS:
                    continue
                if kind == "tcl_package" and token in TCL_CORE_PACKAGES:
                    continue
                key = (rel, line, kind, token)
                if key in seen:
                    continue
                seen.add(key)
                severity = "BLOCKER" if kind in ("prolog_library", "prolog_foreign_directive") else "REVIEW"
                findings.append({
                    "file": rel,
                    "line": line,
                    "kind": kind,
                    "token": token,
                    "severity": severity,
                })
                hit = True
        if not hit:
            clean.append(rel)
    return {
        "scanned_files": len(files),
        "clean_files": len(clean),
        "findings": findings,
        "blocker_count": sum(1 for f in findings if f["severity"] == "BLOCKER"),
        "review_count": sum(1 for f in findings if f["severity"] == "REVIEW"),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--json", action="store_true", help="emit machine-readable JSON")
    ap.add_argument("--strict", action="store_true", help="exit 2 when any BLOCKER finding exists")
    args = ap.parse_args()
    res = audit()
    if args.json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        print(f"FOREIGN_LIB_AUDIT files={res['scanned_files']} clean={res['clean_files']} "
              f"blockers={res['blocker_count']} review={res['review_count']}")
        for f in res["findings"]:
            print(f"  [{f['severity']}] {f['file']}:{f['line']} {f['kind']} -> {f['token']}")
    return 2 if args.strict and res["blocker_count"] else 0


if __name__ == "__main__":
    sys.exit(main())
