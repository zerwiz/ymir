#!/usr/bin/env python3
"""eir_ledger.py — Eir remembers what breaks (plan 356, Part 3). Called by eir-doctor.sh with its health rows.

  eir_ledger.py record [--mended "a b"] [--failed "c d"]   < rows of  "surface","state","detail"

Appends one line per surface to $YMIR_HOME/state/eir/ledger.jsonl (append-only, RULES/06). A surface that broke on
two different days within seven on this machine is named once a week: `repeat: <surface> …`, which Eir hands to the
arm holder. Nothing leaves the machine but what the home itself syncs.
"""
from __future__ import annotations

import argparse
import csv
import getpass
import json
import os
import socket
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

BROKE = {"red", "mended", "mend-failed"}


def now() -> datetime:
    at = os.environ.get("EIR_NOW")
    return datetime.fromisoformat(at) if at else datetime.now(timezone.utc)


def rows_of(text: str):
    for row in csv.reader((l.strip() for l in text.splitlines() if l.strip().startswith('"'))):
        if len(row) >= 2:
            yield row[0], row[1], ",".join(row[2:])


def verdict(surface: str, state: str, mended: set, failed: set) -> str:
    if surface in failed:
        return "mend-failed"
    if surface in mended:
        return "mended"
    return {"ok": "green", "skip": "skipped"}.get(state, "red")


def release() -> str:
    link = Path(__file__).resolve().parents[2]
    return link.name if link.parent.name == "releases" else "tree"


def recent_break_days(book: Path, machine: str, since: datetime) -> dict:
    days: dict = {}
    if not book.is_file():
        return days
    with book.open(encoding="utf-8") as f:
        for line in f:
            try:
                r = json.loads(line)
                at = datetime.fromisoformat(r["time"])
            except (ValueError, KeyError):
                continue
            if r.get("machine") == machine and r.get("verdict") in BROKE and at >= since:
                days.setdefault(r["surface"], set()).add(at.date())
    return days


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("verb", choices=["record"])
    ap.add_argument("--mended", default="")
    ap.add_argument("--failed", default="")
    args = ap.parse_args()
    home = os.environ.get("YMIR_HOME")
    if not home:
        sys.exit("error: the home is unresolved\nhelp: set YMIR_HOME")
    folder = Path(home) / "state" / "eir"
    folder.mkdir(parents=True, exist_ok=True)
    book, told_at = folder / "ledger.jsonl", folder / "told.json"
    machine = os.environ.get("YMIR_SEAT") or socket.gethostname().split(".")[0]
    at = now()
    mended, failed = set(args.mended.split()), set(args.failed.split())
    rows = []
    for surface, state, detail in rows_of(sys.stdin.read()):
        v = verdict(surface, state, mended, failed)
        rows.append({"time": at.isoformat(), "machine": machine, "user": getpass.getuser(), "release": release(),
                     "surface": surface, "verdict": v, "cause": "" if v == "green" else detail[:240],
                     "fix": "eir-doctor.sh fix" if v == "mended" else ""})
    with book.open("a", encoding="utf-8") as f:
        f.writelines(json.dumps(r, ensure_ascii=False) + "\n" for r in rows)
    days = recent_break_days(book, machine, at - timedelta(days=7))
    try:
        told = json.loads(told_at.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        told = {}  # nothing asked yet
    fresh = False
    for r in rows:
        s, key = r["surface"], f"{machine}:{r['surface']}"
        if r["verdict"] not in BROKE or len(days.get(s, ())) < 2:
            continue
        if key in told and at - datetime.fromisoformat(told[key]) < timedelta(days=7):
            continue
        told[key], fresh = at.isoformat(), True
        print(f"repeat: {s} broke on {len(days[s])} days of the last 7 on {machine} — find the cause: {r['cause']}")
    if fresh:
        told_at.write_text(json.dumps(told) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
