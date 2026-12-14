#!/usr/bin/env python3
"""steer_collect.py — collect the operator's own turns from the harness session stores (plan 355, step 1).

# card:
#   id: steer-collect
#   does: gather the operator's own turns from pi and Claude Code sessions into the private home
#   when: learn from steering; what did he correct; collect chat sessions
#   run: python3 bin/records/steer_collect.py [--days 30] [--dry-run]
#   effect: write
#   reason: sessions.sh counts sessions; nothing kept what the operator said in them
# end card

It reads only what is new since its last run and writes to $YMIR_HOME/hodd/memory/steers/<seat>.jsonl, append-only.
Nothing is sent anywhere and no model is called. A turn stamped from an agent or a script is not his; a turn (or the
line before it) that looks like it carries a secret is dropped whole; vault and confidential sessions are never read.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SECRET = re.compile(
    r"ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abpr]-[A-Za-z0-9-]{10,}"
    r"|-----BEGIN [A-Z ]*PRIVATE KEY|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}|\d{8,10}:[A-Za-z0-9_-]{35}"
    r"|(?i:(?:password|passwd|secret|token|api[_-]?key)\s*[:=]\s*\S{8,})")
FORBIDDEN_CWD = re.compile(r"(?i)confidential|hnitbj|/vault(/|$)")
STAMP = re.compile(r"^\[(?:reply )?from ([^\]]*)\]")
NOISE = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)
LIMIT = 4000  # a longer turn is a brief or a paste, not a steer


def home() -> Path:
    if os.environ.get("YMIR_HOME"):
        return Path(os.environ["YMIR_HOME"])
    r = subprocess.run(["bash", "-c", '. "$1" && ymir_home_root out && printf %s "$out"', "_",
                        str(ROOT / "bin" / "vault" / "hoard-lib.sh")], capture_output=True, text=True)
    if r.returncode != 0 or not r.stdout:
        sys.exit("error: the home did not resolve\nhelp: set YMIR_HOME")
    return Path(r.stdout)


def text_of(content) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
    return ""


def his(text: str) -> bool:
    if not text or text.startswith("<") or len(text) > LIMIT or "eindri-bearings" in text:
        return False
    m = STAMP.match(text)
    return not m or m.group(1).startswith(("the operator", "the Allfather"))


def read(path: Path, tool: str, state: dict, since: float):
    """Yield his new turns in one session file. `state` carries the offset and what the next turn needs."""
    with path.open("rb") as f:
        f.seek(state.get("offset", 0))
        while True:
            line = f.readline()
            if not line.endswith(b"\n"):
                break  # a half-written line is read next time
            state["offset"] = f.tell()
            try:
                row = json.loads(line)
            except ValueError:
                continue
            if row.get("type") == "session":
                state["cwd"] = row.get("cwd", "")
                continue
            msg = row.get("message") if isinstance(row.get("message"), dict) else None
            if msg is None or row.get("isSidechain") or row.get("isMeta") or row.get("type") not in ("user", "assistant", "message"):
                continue
            state["cwd"] = row.get("cwd") or state.get("cwd", "")
            text = NOISE.sub("", text_of(msg.get("content"))).strip()
            if msg.get("role") == "assistant" and text:
                state["before"] = "" if SECRET.search(text) else text[:500]
                continue
            if msg.get("role") != "user" or not text:
                continue
            first, state["turns"] = not state.get("turns"), state.get("turns", 0) + 1
            if first and "/.yggdrasil/" in state["cwd"]:
                continue  # the first turn of a worker's session is its brief
            if not his(text) or SECRET.search(text) or FORBIDDEN_CWD.search(state["cwd"]):
                continue
            at = str(row.get("timestamp") or "")
            try:
                if datetime.fromisoformat(at.replace("Z", "+00:00")).timestamp() < since:
                    continue
            except ValueError:
                pass  # an unreadable time is kept: the cursor already stops a second read
            yield {"tool": tool, "session": str(row.get("sessionId") or path.stem), "at": at,
                   "text": text, "before": state.get("before", "")}


def stores():
    user = Path(os.environ.get("HOME") or Path.home())
    yield from (("claude", p) for p in sorted((user / ".claude" / "projects").glob("*/*.jsonl")))
    yield from (("pi", p) for p in sorted((user / ".pi" / "agent" / "sessions").glob("*/*.jsonl")))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--days", type=int, default=30, help="how far back the first read goes")
    ap.add_argument("--dry-run", action="store_true", help="count, write nothing")
    args = ap.parse_args()
    h = home()
    seat = os.environ.get("YMIR_SEAT") or socket.gethostname().split(".")[0]
    out = h / "hodd" / "memory" / "steers" / f"{seat}.jsonl"
    cursor = h / "state" / f"steer-cursor-{seat}.json"
    try:
        seen = json.loads(cursor.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        seen = {}  # the first run
    since = time.time() - args.days * 86400
    found = []
    for tool, path in stores():
        st = path.stat()
        state = seen.get(str(path), {})
        if st.st_size <= state.get("offset", 0) or st.st_mtime < since:
            continue
        found += [{**row, "machine": seat} for row in read(path, tool, state, since)]
        seen[str(path)] = state
    if args.dry_run:
        print(f"steers: {len(found)} new turn(s); nothing written")
        return
    if found:
        out.parent.mkdir(parents=True, exist_ok=True)
        with out.open("a", encoding="utf-8") as f:
            f.writelines(json.dumps(r, ensure_ascii=False) + "\n" for r in found)
    cursor.parent.mkdir(parents=True, exist_ok=True)
    cursor.write_text(json.dumps(seen) + "\n", encoding="utf-8")
    print(f"steers: {len(found)} new turn(s) -> {out}")


if __name__ == "__main__":
    main()
