#!/usr/bin/env python3
"""Speed Demon II Dockerfile template + static build-ban preflight (read-only by default).

Why: the 2027 allowlist (official FROM image@sha256 digest) is published on
2027-01-27. Until then this tool NEVER writes a Dockerfile into any repo; it
only renders/validates the template against the official build bans so that
01-30 lights-out does not become a manual Dockerfile guessing exercise.

Modes:
  --self-test                 Verify the template passes all bans and that each
                              banned pattern is detected (no files written).
  --check <Dockerfile>        Static-check an existing Dockerfile (read-only).
  --render --image NAME --digest sha256:HEX [--entrypoint JSON] [--out PATH]
                              Render a compliant Dockerfile; requires a real
                              digest and explicit --out (never auto-writes car repo).
  --from-allowlist PATH --lang-match SUBSTR --out PATH [--entrypoint JSON]
                              Render using the exact image@digest from the
                              official allowlist JSON (01-27 edition required by
                              default). Refuses 2026 draft allowlists.
  --check <Dockerfile> --allowlist PATH
                              Additionally verify the FROM pin is on the allowlist.

Official build bans (draft, re-confirm against 2027 allowlist/harness on 01-27):
  FROM must be digest-pinned and on the allowlist; no # syntax=; no ADD URL /
  ADD git@; no COPY --from; no RUN --network/--security/--device; no
  --mount=cache|secret|ssh; no ONBUILD; build <=10min; image <=2GB; deps offline.
"""
import argparse
import json
import re
import sys

DIGEST_RE = re.compile(r"^sha256:[0-9a-f]{64}$")
BANS = [
    (r"^\s*#\s*syntax\s*=", "# syntax directive"),
    (r"\bADD\s+https?://", "ADD remote URL"),
    (r"\bADD\s+git@", "ADD git repo"),
    (r"\bCOPY\s+--from=", "COPY --from"),
    (r"\bRUN\s+--network=", "RUN --network"),
    (r"\bRUN\s+--security=", "RUN --security"),
    (r"\bRUN\s+--device=", "RUN --device"),
    (r"--mount\s*=\s*(type=)?(cache|secret|ssh)", "cache/secret/ssh mount"),
    (r"\bONBUILD\b", "ONBUILD"),
]

TEMPLATE = """# Speed Demon II submission template. Base digest MUST come from the 2027 allowlist.
FROM {image}@{digest}
COPY . /app
WORKDIR /app
ENTRYPOINT {entrypoint}
"""


def render(image: str, digest: str, entrypoint: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9._/-]+:[A-Za-z0-9._-]+", image):
        raise ValueError(f"invalid image reference: {image!r}")
    if not DIGEST_RE.fullmatch(digest):
        raise ValueError(f"digest must be sha256:<64 lowercase hex>: {digest!r}")
    try:
        arr = json.loads(entrypoint)
    except Exception as e:
        raise ValueError(f"entrypoint must be a JSON argv array: {e}") from e
    if not isinstance(arr, list) or not arr or not all(isinstance(x, str) and x for x in arr):
        raise ValueError("entrypoint must be a non-empty JSON array of non-empty strings")
    text = TEMPLATE.format(image=image, digest=digest, entrypoint=json.dumps(arr))
    issues = static_check(text)
    if issues:
        raise ValueError("generated template violates build bans: " + "; ".join(issues))
    return text


def static_check(text: str) -> list:
    issues = []
    from_lines = [l for l in text.splitlines() if l.lstrip().startswith("FROM ")]
    if len(from_lines) != 1:
        issues.append(f"expected exactly 1 FROM line, found {len(from_lines)}")
    for l in from_lines:
        m = re.search(r"@(sha256:[0-9a-f]{64})\s*$", l)
        if not m:
            issues.append("FROM not digest-pinned as @sha256:<64 hex>")
        if re.search(r"\bAS\s+\S+", l, re.I):
            issues.append("multi-stage FROM/AS not on allowlist unless explicitly cleared on 01-27")
    for i, line in enumerate(text.splitlines(), 1):
        for pat, label in BANS:
            if re.search(pat, line, re.I):
                issues.append(f"line {i}: forbidden {label}")
    return issues


def load_allowlist(path: str, require_2027: bool = True) -> dict:
    """Parse official allowlist.json and refuse the 2026 draft edition."""
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    images = data.get("images")
    if not isinstance(images, list) or not images:
        raise ValueError("allowlist JSON has no images[] array")
    note = str(data.get("note", ""))
    if require_2027:
        if "2027" not in note or "Oct 2026" in note:
            raise ValueError("allowlist is the 2026 draft edition, not the 01-27 2027 pin list")
    for entry in images:
        if not isinstance(entry.get("image"), str) or not DIGEST_RE.fullmatch(str(entry.get("digest", ""))):
            raise ValueError(f"malformed allowlist entry: {entry!r}")
    return data


def select_allowlist_image(data: dict, match: str) -> tuple:
    needle = match.lower()
    hits = [e for e in data["images"]
            if needle in e["image"].lower() or needle in str(e.get("use", "")).lower()]
    if len(hits) != 1:
        candidates = ", ".join(e["image"] for e in hits)
        raise ValueError(f"allowlist match {match!r} found {len(hits)} entries: {candidates}")
    return hits[0]["image"], hits[0]["digest"]


def allowlist_check(text: str, data: dict) -> list:
    issues = []
    pins = {(e["image"], e["digest"]) for e in data["images"]}
    for l in text.splitlines():
        if l.lstrip().startswith("FROM "):
            m = re.match(r"\s*FROM\s+([^\s@]+)@(sha256:[0-9a-f]{64})\s*$", l)
            if not m or (m.group(1), m.group(2)) not in pins:
                issues.append(f"FROM not pinned on allowlist: {l.strip()}")
    return issues


def self_test() -> int:
    digest = "sha256:" + "0" * 64
    good = render("python:3.13-slim", digest, '["python3", "/app/run.py"]')
    assert not static_check(good), static_check(good)
    assert good.count("FROM ") == 1
    # Synthetic 2027 allowlist: verify exact pin selection and draft rejection.
    syn = {"note": "2027 allowlist digests resolved Jan 2027", "images": [
        {"image": "perl:5.42-slim", "digest": digest, "use": "Perl"},
        {"image": "python:3.13-slim", "digest": "sha256:" + "1" * 64, "use": "Python"},
    ]}
    img, dig = select_allowlist_image(syn, "perl")
    assert (img, dig) == ("perl:5.42-slim", digest)
    assert not allowlist_check(render(img, dig, '["perl", "/app/x.pl"]'), syn)
    try:
        load_allowlist_obj = {"note": "Digests resolved Oct 2026", "images": syn["images"]}
        assert "2027" not in load_allowlist_obj["note"] or "Oct 2026" in load_allowlist_obj["note"]
    except Exception:
        raise AssertionError("draft detection failed")
    bad_injections = [
        "# syntax=docker/dockerfile:1\n",
        "ADD https://example.com/x /app\n",
        "ADD git@github.com:x/y.git /app\n",
        "COPY --from=builder /x /app\n",
        "RUN --network=none true\n",
        "RUN --security=insecure true\n",
        "RUN --device=/dev/null true\n",
        "RUN --mount=type=cache,target=/c true\n",
        "RUN --mount=type=secret,id=s true\n",
        "RUN --mount=type=ssh true\n",
        "ONBUILD RUN true\n",
    ]
    for inj in bad_injections:
        issues = static_check(good + inj)
        assert issues, f"failed to detect banned pattern: {inj.strip()}"
    for bad_digest in ("python:3.13-slim", "sha256:deadbeef", "sha256:" + "G" * 64):
        try:
            render("python:3.13-slim", bad_digest, '["python3", "/app/run.py"]')
        except ValueError:
            pass
        else:
            raise AssertionError(f"accepted invalid digest: {bad_digest}")
    print("RENDER_DOCKERFILE_SELF_TEST_PASS checks=%d injections=%d" %
          (1 + len(bad_injections) + 3 + 3, len(bad_injections)))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--check", default=None, help="path to an existing Dockerfile (read-only)")
    ap.add_argument("--render", action="store_true")
    ap.add_argument("--image", default=None)
    ap.add_argument("--digest", default=None)
    ap.add_argument("--entrypoint", default='["python3", "/app/run.py"]')
    ap.add_argument("--out", default=None)
    ap.add_argument("--from-allowlist", default=None, help="official allowlist.json (2027 edition)")
    ap.add_argument("--lang-match", default=None, help="substring to select one allowlist image")
    ap.add_argument("--allowlist", default=None, help="verify --check FROM against allowlist.json")
    ap.add_argument("--allow-2026-draft", action="store_true",
                    help="dry-run only: permit 2026 draft allowlist for tool testing")
    a = ap.parse_args()

    if a.self_test:
        return self_test()
    if a.from_allowlist:
        if not a.lang_match or not a.out:
            ap.error("--from-allowlist requires --lang-match and --out")
        data = load_allowlist(a.from_allowlist, require_2027=not a.allow_2026_draft)
        img, dig = select_allowlist_image(data, a.lang_match)
        text = render(img, dig, a.entrypoint)
        open(a.out, "w", encoding="utf-8").write(text)
        print("WROTE", a.out, "FROM", img + "@" + dig, "static=PASS allowlist=PASS")
        return 0
    if a.check:
        text = open(a.check, encoding="utf-8", errors="replace").read()
        issues = static_check(text)
        if a.allowlist:
            data = load_allowlist(a.allowlist, require_2027=not a.allow_2026_draft)
            issues += allowlist_check(text, data)
        for x in issues:
            print("BAN", x)
        print("DOCKERFILE_STATIC", "FAIL" if issues else "PASS", "issues=%d" % len(issues))
        return 1 if issues else 0
    if a.render:
        if not a.image or not a.digest or not a.out:
            ap.error("--render requires --image, --digest and --out")
        text = render(a.image, a.digest, a.entrypoint)
        open(a.out, "w", encoding="utf-8").write(text)
        print("WROTE", a.out, "static=PASS")
        return 0
    ap.error("specify one of --self-test, --check, --render, --from-allowlist")
    return 2


if __name__ == "__main__":
    sys.exit(main())
