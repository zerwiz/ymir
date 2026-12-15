#!/usr/bin/env python3
# card:
#   id: secrets-perms
#   does: find group/world-readable config files that contain a key-shaped secret (P-0183, plan 440)
#   when: Eir's secrets-perms surface; audit readable config on a seat
#   run: python3 bin/ward/secrets_perms.py --home "$YMIR_HOME"
#   effect: read
#   test: bin/agents/tests/test_secrets_perms.sh
# end card
"""secrets_perms.py — plan 440 item 3: a readable config file that carries a key-shaped value is a fault.

Scans the gate config, the home's config/secret shelves and the seat's agent config directories.
It never prints a secret value: only the path, the mode and what kind of key-shaped string matched.

Exit: 0 clean · 1 a readable key-shaped file was found · 2 usage.
"""
from __future__ import annotations

import argparse
import os
import re
import stat
import subprocess
import sys

KEY_PATTERNS = [
    (re.compile(r"AKIA[0-9A-Z]{16}"), "a cloud access key"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"), "a private key"),
    (re.compile(r"(?:ghp|gho|ghs|ghr)_[A-Za-z0-9]{36}"), "a GitHub token"),
    (re.compile(r"github_pat_[A-Za-z0-9_]{20,}"), "a GitHub token"),
    (re.compile(r"\bsk-[A-Za-z0-9]{20,}"), "an API key"),
    (re.compile(r"xox[baprs]-[A-Za-z0-9-]+"), "a Slack token"),
    (re.compile(r"AIza[0-9A-Za-z_-]{35}"), "a Google key"),
    (re.compile(r"npm_[A-Za-z0-9]{30,}"), "an npm token"),
    (re.compile(r"(?i)\b(?:client[_-]?secret|api[_-]?key|secret[_-]?key|password|passwd|token)\b"
                r"\s*[:=]\s*[\"']?[A-Za-z0-9._/+=-]{8,}"), "a key-shaped setting"),
]

SKIP_DIRS = {".git", "node_modules", "npm", "sessions", "projects", "plugins", "cache",
             "history", "backups", "logs", "log", "skills", "downloads", "file-history"}
SKIP_EXT = (".example", ".age", ".pub", ".md", ".log", ".jsonl", ".png", ".jpg", ".jpeg",
            ".gif", ".webp", ".pdf", ".zip", ".gz", ".tgz", ".so", ".bin")
MAX_BYTES = 2 * 1024 * 1024


def home_of(arg: str | None) -> str:
    if arg:
        return os.path.abspath(os.path.expanduser(arg))
    env = os.environ.get("YMIR_HOME")
    if env:
        return os.path.abspath(os.path.expanduser(env))
    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vault", "hoard-lib.sh")
    out = subprocess.run(["bash", "-c", '. "$1" && ymir_home_root H && printf %s "$H"', "_", lib],
                         capture_output=True, text=True)
    home = (out.stdout or "").strip()
    if not home:
        raise SystemExit("secrets-perms: no home resolved (set $YMIR_HOME)")
    return os.path.abspath(os.path.expanduser(home))


def roots(home: str) -> list[tuple[str, int]]:
    out: list[tuple[str, int]] = []
    gate = os.environ.get("YMIR_GATE_CONFIG") or os.environ.get("YMIR_GATE_DIR")
    if gate:
        out.append((os.path.expanduser(gate), 3))
    out.append((os.path.join(os.path.expanduser("~"), "gimle", "gate", "config"), 2))
    out.append((os.path.join(home, "config"), 2))
    out.append((os.path.join(home, "hodd", "secrets"), 1))
    out.append((os.path.join(home, "hodd", "identity"), 1))
    for sub in (".pi/agent", ".claude", ".codex", ".config/ymir", ".config/opencode",
                ".config/gimle", ".config/authelia"):
        out.append((os.path.join(os.path.expanduser("~"), sub), 2))
    # keep only existing paths, and drop duplicates
    seen, kept = set(), []
    for path, depth in out:
        real = os.path.realpath(path)
        if real in seen or not os.path.exists(path):
            continue
        seen.add(real)
        kept.append((path, depth))
    return kept


def files_under(path: str, max_depth: int):
    if os.path.isfile(path):
        yield path
        return
    base_depth = path.rstrip(os.sep).count(os.sep)
    for cur, dirs, files in os.walk(path):
        depth = cur.rstrip(os.sep).count(os.sep) - base_depth
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not d.startswith(".git")]
        if depth >= max_depth:
            dirs[:] = []
        for name in files:
            yield os.path.join(cur, name)


def key_shape(text: str) -> str:
    for pat, kind in KEY_PATTERNS:
        if pat.search(text):
            return kind
    return ""


def scan(home: str):
    findings = []
    seen = set()
    for root, depth in roots(home):
        for path in files_under(root, depth):
            real = os.path.realpath(path)
            if real in seen:
                continue
            seen.add(real)
            name = os.path.basename(path)
            if name.startswith(".backup") or name.endswith(SKIP_EXT) or ".bak-" in name:
                continue
            try:
                st = os.stat(path)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode):
                continue
            if not (st.st_mode & 0o044):
                continue
            if st.st_size > MAX_BYTES:
                continue
            try:
                with open(path, "rb") as fh:
                    raw = fh.read()
            except OSError:
                continue
            if b"\x00" in raw[:8192]:
                continue
            kind = key_shape(raw.decode("utf-8", errors="replace"))
            if kind:
                findings.append((path, stat.S_IMODE(st.st_mode), kind))
    return findings


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--home", default=None, help="the private home (default $YMIR_HOME)")
    ap.add_argument("--quiet", action="store_true", help="exit code only, print nothing")
    args = ap.parse_args(argv)
    home = home_of(args.home)
    found = scan(home)
    if not args.quiet:
        for path, mode, kind in found:
            print(f"{path} mode {mode:o} contains {kind}; chmod 600 it")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
