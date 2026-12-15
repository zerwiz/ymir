#!/usr/bin/env python3
# card:
#   id: session-secret-scan
#   does: scan the session transcript and recent scratch files for a secret value (P-0104/P-0105, plan 440)
#   when: secret-guard --session-scan; Claude SessionEnd hook
#   run: python3 bin/vault/session_scan.py --home "$YMIR_HOME" --transcript-file FILE
#   effect: read
#   test: bin/vault/tests/test_session_secret_scan.sh
# end card
"""session_scan.py — plan 440 item 1: a secret that reached a transcript or a scratch file is caught at session end.

It never prints a value: only the path and what kind of shape matched. Values are read into memory from
the home's plaintext secret shelf and never written anywhere.
"""
from __future__ import annotations

import argparse
import os
import re
import stat
import sys
import time

PATTERNS = [
    (re.compile(r"AKIA[0-9A-Z]{16}"), "a cloud access key"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"), "a private key"),
    (re.compile(r"(?:ghp|gho|ghs|ghr)_[A-Za-z0-9]{36}"), "a GitHub token"),
    (re.compile(r"github_pat_[A-Za-z0-9_]{20,}"), "a GitHub token"),
    (re.compile(r"\bsk-[A-Za-z0-9]{20,}"), "an API key"),
    (re.compile(r"xox[baprs]-[A-Za-z0-9-]+"), "a Slack token"),
    (re.compile(r"AIza[0-9A-Za-z_-]{35}"), "a Google key"),
    (re.compile(r"npm_[A-Za-z0-9]{30,}"), "an npm token"),
]
MAX_BYTES = 2 * 1024 * 1024
MAX_SCRATCH_FILES = 500


def secret_values(home: str) -> list[str]:
    out: list[str] = []
    shelf = os.path.join(home, "hodd", "secrets") if home else ""
    if shelf and os.path.isdir(shelf):
        for name in sorted(os.listdir(shelf)):
            if name.startswith(".") or name.endswith((".age", ".pub", ".example")) or ".bak" in name:
                continue
            path = os.path.join(shelf, name)
            try:
                if not stat.S_ISREG(os.stat(path).st_mode):
                    continue
                with open(path, encoding="utf-8", errors="replace") as fh:
                    for line in fh:
                        line = line.strip()
                        if not line or line.startswith("#") or "=" not in line:
                            continue
                        _, _, val = line.partition("=")
                        val = val.strip().strip('"').strip("'")
                        if len(val) >= 8:
                            out.append(val)
            except OSError:
                continue
    return out


def recent_files(directory: str, since_seconds: int) -> list[str]:
    cutoff = time.time() - since_seconds
    found = []
    for cur, dirs, files in os.walk(directory):
        dirs[:] = [d for d in dirs if d not in (".git", "node_modules")]
        for name in files:
            path = os.path.join(cur, name)
            try:
                st = os.stat(path)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode) or st.st_size > MAX_BYTES or st.st_mtime < cutoff:
                continue
            found.append((st.st_mtime, path))
    found.sort(reverse=True)
    return [p for _, p in found[:MAX_SCRATCH_FILES]]


def shape_of(text: str, values: list[str]) -> str:
    for pat, kind in PATTERNS:
        if pat.search(text):
            return kind
    for val in values:
        if val and val in text:
            return "a value from the home secret shelf"
    return ""


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--home", default=os.environ.get("YMIR_HOME", ""))
    ap.add_argument("--since-min", type=int, default=180)
    ap.add_argument("--transcript-file", action="append", default=[])
    ap.add_argument("--transcript-dir", action="append", default=[])
    ap.add_argument("--scratch-dir", action="append", default=[])
    args = ap.parse_args(argv)
    since = max(1, args.since_min) * 60
    values = secret_values(args.home)
    files: list[str] = []
    seen: set[str] = set()

    def add(path: str):
        real = os.path.realpath(path)
        if real not in seen and os.path.isfile(path):
            seen.add(real)
            files.append(path)

    for path in args.transcript_file:
        add(path)
    for d in args.transcript_dir:
        for path in recent_files(d, since):
            add(path)
    scratch_dirs = args.scratch_dir or [os.environ.get("TMPDIR", "/tmp")]
    for d in scratch_dirs:
        for path in recent_files(d, since):
            add(path)

    hits = 0
    for path in files:
        try:
            st = os.stat(path)
            if not (st.st_mode & 0o044) and False:
                pass
            with open(path, "rb") as fh:
                raw = fh.read(MAX_BYTES + 1)
        except OSError:
            continue
        if len(raw) > MAX_BYTES or b"\x00" in raw[:8192]:
            continue
        kind = shape_of(raw.decode("utf-8", errors="replace"), values)
        if kind:
            hits += 1
            print(f"secret-guard: session scan found {kind} in {path}", file=sys.stderr)
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
