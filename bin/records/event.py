#!/usr/bin/env python3
# card:
#   id: event-record
#   does: write one JSON line per event to the house log, and read the log back
#   when: record an event; one event log; house event record; what happened in order
#   run: python3 bin/records/event.py emit --type <type> [--session <id>] [--detail <text>]
#   effect: read, write
#   test: bin/records/tests/test_event.sh
#   reason: scripts each logged in their own shape; this is the one line shape (plan 395 item 14, doc 15), with a sequence a reader can trust
# end card
"""event.py — one event record for the house (plan 395 item 14).

Every script that wants to say "this happened" writes the same line to the same log, so one reader can follow the
house in order. One JSON object per line:

    {"v": 1, "seat": "<seat>", "session": "<id or empty>", "seq": <n>, "time": "<UTC ISO>", "type": "<dotted.type>",
     "detail": "<short text, never a secret>"}

    event.py emit --type T [--session S] [--detail D]    append one line; print its seq
    event.py tail [N]                                   the last N lines (default 20)
    event.py check                                      every line is whole, versioned, and seq only goes up

The log is $YMIR_EVENT_LOG, else <state shelf>/events.jsonl. `seq` counts up in the file, taken under a lock, so two
writers never share a number. A type is lower-case words joined by dots (`errand.done`, `fleet.road.none`); OpenTelemetry
export is a later reader of this file, not a different writer.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import os
import re
import socket
import subprocess
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TYPE = re.compile(r"^[a-z][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)*$")
VERSION = 1


def log_path() -> str:
    given = os.environ.get("YMIR_EVENT_LOG")
    if given:
        return given
    done = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1 && hoard_state_dir _s >/dev/null 2>&1 && printf %s "$_s"', "_",
                           os.path.join(ROOT, "bin", "vault", "hoard-lib.sh")], capture_output=True, text=True)
    base = done.stdout.strip() or os.path.join(ROOT, "state")
    return os.path.join(base, "events.jsonl")


def seat() -> str:
    return os.environ.get("YMIR_SEAT_NAME") or socket.gethostname().split(".")[0]


def last_seq(fh) -> int:
    fh.seek(0)
    seq = 0
    for line in fh:
        try:
            seq = max(seq, int(json.loads(line)["seq"]))
        except (ValueError, KeyError, TypeError):
            continue
    return seq


def emit(kind: str, session: str, detail: str) -> int:
    if not TYPE.match(kind):
        raise SystemExit(f"event: '{kind}' is not a type: lower-case words joined by dots, like errand.done")
    path = log_path()
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "a+", encoding="utf-8") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        seq = last_seq(fh) + 1
        row = {"v": VERSION, "seat": seat(), "session": session, "seq": seq,
               "time": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "type": kind,
               "detail": " ".join(detail.split())[:300]}
        fh.seek(0, os.SEEK_END)
        fh.write(json.dumps(row, ensure_ascii=False) + "\n")
        fh.flush()
    return seq


def check(path: str) -> list[str]:
    bad, prev = [], 0
    try:
        with open(path, encoding="utf-8") as fh:
            for n, line in enumerate(fh, 1):
                try:
                    row = json.loads(line)
                except ValueError:
                    bad.append(f"line {n}: not JSON")
                    continue
                if row.get("v") != VERSION or not TYPE.match(str(row.get("type", ""))):
                    bad.append(f"line {n}: no version or a bad type")
                if not isinstance(row.get("seq"), int) or row["seq"] <= prev:
                    bad.append(f"line {n}: seq does not go up")
                else:
                    prev = row["seq"]
    except OSError as exc:
        bad.append(str(exc))
    return bad


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="the house's one event record")
    sub = ap.add_subparsers(dest="verb", required=True)
    e = sub.add_parser("emit")
    e.add_argument("--type", required=True)
    e.add_argument("--session", default=os.environ.get("YMIR_SESSION", ""))
    e.add_argument("--detail", default="")
    t = sub.add_parser("tail")
    t.add_argument("n", nargs="?", type=int, default=20)
    sub.add_parser("check")
    a = ap.parse_args(argv)
    if a.verb == "emit":
        print(emit(a.type, a.session, a.detail))
        return 0
    path = log_path()
    if a.verb == "tail":
        try:
            with open(path, encoding="utf-8") as fh:
                print("".join(fh.readlines()[-a.n:]), end="")
        except OSError:
            pass
        return 0
    bad = check(path)
    for item in bad:
        print(item)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
