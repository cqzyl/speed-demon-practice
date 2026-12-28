#!/usr/bin/env python3
"""GitHub API push fallback for Speed Demon II race-window commits.

Why: direct github.com:443 git pushes intermittently fail on this host while
api.github.com stays reachable. In the 48h race every valid push refuels the
car and every failed push costs -1% cumulative speed, so an atomic single-commit
API fallback is part of the race kit.

Safety:
  * Token is obtained via `git credential fill` and never printed.
  * Proxy env vars are stripped (local proxy gives CONNECT 502 for GitHub).
  * The 2027 car repo is refused unless --allow-car AND --guard-ok AND the
    pre-race whitelist deadline has passed (Beijing 2027-01-29 23:00).
  * Default target is the separate public practice repo.

Usage:
  python api_push_fallback.py --self-test
  python api_push_fallback.py --repo cqzyl/speed-demon-practice \
      --root <local-repo> --files tools/foo.py,README.md -m "msg" [--dry-run]
  python api_push_fallback.py --repo cqzyl/speed-demon-2-car --allow-car \
      --guard-ok --root <car-repo> --files <whitelisted race files> -m "msg"
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import subprocess
import sys
import time
import urllib.parse

API = "https://api.github.com"
CAR_REPO = "cqzyl/speed-demon-2-car"
PRACTICE_REPO = "cqzyl/speed-demon-practice"
# 2027-01-29 23:00 Beijing = 2027-01-29 15:00 UTC (pre-race whitelist deadline)
RACE_WINDOW_UTC = dt.datetime(2027, 1, 29, 15, 0, tzinfo=dt.timezone.utc)


def get_token() -> str:
    """Read the stored GitHub token without ever printing it."""
    p = subprocess.run(
        ["git", "credential", "fill"],
        input="protocol=https\nhost=github.com\n\n",
        capture_output=True,
        text=True,
        timeout=30,
    )
    if p.returncode != 0:
        raise RuntimeError("git credential fill failed")
    for line in p.stdout.splitlines():
        if line.startswith("password="):
            tok = line[len("password="):].strip()
            if tok:
                return tok
    raise RuntimeError("no GitHub credential found")


def clean_env() -> dict:
    env = dict(os.environ)
    for k in ("HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"):
        env.pop(k, None)
    return env


def api(method: str, path: str, tok: str, payload=None, retries: int = 4):
    cmd = [
        "curl", "-sS", "--max-time", "30", "-X", method,
        "-H", "Authorization: Bearer " + tok,
        "-H", "Accept: application/vnd.github+json",
        "-H", "Content-Type: application/json",
        API + path,
    ]
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    if data is not None:
        cmd += ["--data-binary", "@-"]
    last = ""
    for attempt in range(retries):
        p = subprocess.run(cmd, input=data, env=clean_env(), capture_output=True)
        body = p.stdout.decode("utf-8", "replace")
        try:
            d = json.loads(body)
        except Exception:
            last = body[:250]
            time.sleep(2)
            continue
        if isinstance(d, dict) and "message" in d and "sha" not in d and method != "GET":
            last = body[:250]
            time.sleep(2)
            continue
        return d
    raise RuntimeError(f"API failed {method} {path}: {last}")


def load_files(root: str, rels: list[str]) -> list[dict]:
    items = []
    for rel in rels:
        if not rel or rel.startswith("/") or ".." in rel.split("/"):
            raise ValueError(f"unsafe path: {rel!r}")
        full = os.path.join(root, rel.replace("/", os.sep))
        if not os.path.isfile(full):
            raise FileNotFoundError(full)
        with open(full, "rb") as f:
            raw = f.read()
        text = raw.decode("utf-8")
        items.append({"path": rel, "mode": "100644", "type": "blob", "content": text})
    return items


def push_single(repo: str, root: str, rels: list[str], message: str, tok: str,
                branch: str = "main", dry_run: bool = False) -> dict:
    """One atomic Git Data API commit for all files (1 valid push)."""
    base = "/repos/" + repo
    items = load_files(root, rels)
    if dry_run:
        return {"mode": "single", "dry_run": True, "repo": repo, "branch": branch,
                "files": [x["path"] for x in items], "message": message}
    ref_obj = api("GET", base + "/git/ref/heads/" + urllib.parse.quote(branch), tok)
    parent = ref_obj["object"]["sha"]
    parent_commit = api("GET", base + "/git/commits/" + parent, tok)
    base_tree = parent_commit["tree"]["sha"]
    tree = api("POST", base + "/git/trees", tok, {"base_tree": base_tree, "tree": items})["sha"]
    commit = api("POST", base + "/git/commits", tok,
                 {"message": message, "tree": tree, "parents": [parent]})["sha"]
    api("PATCH", base + "/git/refs/heads/" + urllib.parse.quote(branch), tok,
        {"sha": commit, "force": False})
    return {"mode": "single", "repo": repo, "branch": branch, "commit": commit,
            "files": [x["path"] for x in items]}


def push_contents(repo: str, root: str, rels: list[str], message: str, tok: str,
                  branch: str = "main", dry_run: bool = False) -> dict:
    """Fallback: one Contents API PUT per file (use only if Git Data API blocked)."""
    import base64
    base = "/repos/" + repo
    results = []
    for rel in rels:
        full = os.path.join(root, rel.replace("/", os.sep))
        if not rel or rel.startswith("/") or ".." in rel.split("/") or not os.path.isfile(full):
            raise ValueError(f"unsafe/missing path: {rel!r}")
        content = base64.b64encode(open(full, "rb").read()).decode("ascii")
        payload = {"message": message, "content": content, "branch": branch}
        if dry_run:
            results.append({"path": rel, "dry_run": True})
            continue
        cur = api("GET", base + "/contents/" + rel + "?ref=" + urllib.parse.quote(branch), tok)
        if isinstance(cur, dict) and cur.get("sha"):
            payload["sha"] = cur["sha"]
        out = api("PUT", base + "/contents/" + rel, tok, payload)
        results.append({"path": rel, "commit": out.get("commit", {}).get("sha", "")[:7]})
    return {"mode": "contents", "repo": repo, "branch": branch, "files": results}


def self_test() -> int:
    tok = get_token()
    if not tok.startswith("gh"):
        print("SELF_TEST FAIL unexpected token shape")
        return 2
    now = dt.datetime.now(dt.timezone.utc)
    assert CAR_REPO == "cqzyl/speed-demon-2-car"
    assert RACE_WINDOW_UTC > dt.datetime(2026, 12, 28, tzinfo=dt.timezone.utc)
    env = clean_env()
    assert not any(k in env for k in ("HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"))
    # Non-destructive remote read proves token reachability on api.github.com
    d = api("GET", "/repos/" + PRACTICE_REPO, tok)
    assert d.get("full_name") == PRACTICE_REPO
    print(f"API_PUSH_FALLBACK_SELF_TEST_PASS token=redacted reachable={d['full_name']} "
          f"race_window_guard={RACE_WINDOW_UTC.isoformat()} now={now.strftime('%Y-%m-%dT%H:%M:%SZ')}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--repo", default=PRACTICE_REPO)
    ap.add_argument("--branch", default="main")
    ap.add_argument("--root", default="")
    ap.add_argument("--files", default="")
    ap.add_argument("-m", "--message", default="")
    ap.add_argument("--mode", choices=("single", "contents"), default="single")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--allow-car", action="store_true")
    ap.add_argument("--guard-ok", action="store_true")
    a = ap.parse_args()
    if a.self_test:
        return self_test()
    if a.repo == CAR_REPO:
        if not a.allow_car or not a.guard_ok:
            print("REFUSED car repo requires --allow-car AND --guard-ok (prepush_guard.py must pass)")
            return 3
        if dt.datetime.now(dt.timezone.utc) < RACE_WINDOW_UTC:
            print("REFUSED pre-race zero-code redline until 2027-01-29 23:00 Beijing")
            return 3
    rels = [x.strip() for x in a.files.split(",") if x.strip()]
    if not a.root or not rels or not a.message:
        print("ERROR --root, --files and -m are required")
        return 2
    tok = get_token()
    fn = push_single if a.mode == "single" else push_contents
    out = fn(a.repo, a.root, rels, a.message, tok, a.branch, a.dry_run)
    print("API_PUSH", json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
