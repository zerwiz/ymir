#!/usr/bin/env python3
"""roads_record.py — the table fleet-status.sh prints, and the record it leaves (plan 393 P1).

A road that did not answer is only useful if somebody is told. So a full measurement is written to the state
shelf with its time, and the session digest reads that record and shows a declared seat with no road in red.

    roads_record.py measured <probe-dir> <json 0|1> <this-machine> <record-file or empty>
    roads_record.py show <record-file> [host]     the last measurement and its age; probes nothing
    roads_record.py alarm <record-file>           one line when a declared seat has no road, else nothing
    roads_record.py intermittent <registry> <host>  exit 0 when the registry marks the seat intermittent

A seat the registry marks `"intermittent": true` sleeps most of the time (a handheld, a phone). When it does not
answer, its road reads `asleep` with the time it last answered: never red, never an alarm.
"""
from __future__ import annotations

import json
import os
import sys
import time

FIELDS = ("ymir", "pin", "update", "load", "failed_units", "voice")


def read_probes(tmp: str, me: str) -> list[dict]:
    rows = []
    with open(os.path.join(tmp, "hosts"), encoding="utf-8") as hosts:
        for line in hosts:
            name, roles, _user, tail, sleeps = (line.rstrip("\n").split("\x1f") + ["", "", "", ""])[:5]
            raw = ["none", "the probe left no answer"]
            path = os.path.join(tmp, name)
            if os.path.exists(path):
                # A probe line may be cut mid-character: `cut -c` on a seat whose ssh session runs in the C locale
                # counts bytes, and a Norse letter split in two stopped every roads record (2026-12-13). Read any bytes.
                with open(path, encoding="utf-8", errors="replace") as fh:
                    raw = fh.read().rstrip("\n").split("\t")
            found = raw[2:] + [""] * len(FIELDS)
            row = {"host": name, "role": roles, "road": raw[0], "why": raw[1] if len(raw) > 1 else "",
                   "declared": bool(tail), "this_machine": name == me}
            row.update({key: found[i] for i, key in enumerate(FIELDS)})
            if sleeps == "1":
                row["intermittent"] = True
                if row["road"] == "none" and name != me:
                    row["road"] = "asleep"
            rows.append(row)
    return rows


def red(rows: list[dict]) -> list[dict]:
    return [r for r in rows if r.get("road") == "none" and r.get("declared") and not r.get("this_machine")]


def mark_last_seen(rows: list[dict], record: str, now: int) -> None:
    """A seat that answered was seen now; one that did not keeps the time the earlier record had."""
    try:
        with open(record, encoding="utf-8") as fh:
            earlier = {r.get("host"): r.get("last_seen") for r in json.load(fh)["fleet"]}
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        earlier = {}
    for r in rows:
        seen = earlier.get(r["host"]) if r["road"] in ("none", "asleep") else now
        if seen:
            r["last_seen"] = seen


def why_of(r: dict) -> str:
    if r.get("road") != "asleep":
        return r.get("why") or "-"
    if not r.get("last_seen"):
        return "asleep — never seen by this record"
    return f"asleep — last seen {age(time.time() - r['last_seen'])}"


def age(seconds: float) -> str:
    seconds = max(0, int(seconds))
    if seconds < 60:
        return f"{seconds}s ago"
    if seconds < 3600:
        return f"{seconds // 60}m ago"
    if seconds < 172800:
        return f"{seconds // 3600}h ago"
    return f"{seconds // 86400}d ago"


def table(rows: list[dict], measured: str) -> str:
    out = [f"fleet[{len(rows)}]{{host,role,road,ymir,pin,load,failed,voice,update,measured,why}}:"]
    for r in rows:
        cells = [r["host"] + (" (this)" if r.get("this_machine") else ""), r["role"], r["road"],
                 r.get("ymir") or "-", r.get("pin") or "-", r.get("load") or "-", r.get("failed_units") or "-",
                 r.get("voice") or "-", r.get("update") or "-", measured, why_of(r)]
        out.append("  " + ",".join('"' + str(c).replace('"', "'") + '"' for c in cells))
    bad = red(rows)
    if bad:
        out.append(f"alarm: RED — {len(bad)} declared seat(s) with no road: "
                   + " · ".join(f"{r['host']} ({r.get('why') or 'no answer'})" for r in bad))
    return "\n".join(out)


def main(argv: list[str]) -> int:
    if len(argv) == 5 and argv[0] == "measured":
        tmp, as_json, me, record = argv[1], argv[2] == "1", argv[3], argv[4]
        rows = read_probes(tmp, me)
        if record:
            mark_last_seen(rows, record, int(time.time()))
            try:
                os.makedirs(os.path.dirname(record) or ".", exist_ok=True)
                part = f"{record}.{os.getpid()}.part"
                with open(part, "w", encoding="utf-8") as fh:
                    json.dump({"measured_at": int(time.time()), "from": me, "fleet": rows}, fh, indent=1)
                os.replace(part, record)
            except OSError as exc:
                print(f"fleet-status: the measurement was not recorded: {exc}", file=sys.stderr)
        print(json.dumps({"fleet": rows}, indent=1) if as_json else table(rows, "now"))
        return 0
    if len(argv) == 3 and argv[0] == "intermittent":
        try:
            with open(argv[1], encoding="utf-8") as fh:
                seat = (json.load(fh).get("hosts") or {}).get(argv[2]) or {}
        except (OSError, ValueError, AttributeError):
            return 1
        return 0 if seat.get("intermittent") is True else 1
    if len(argv) >= 2 and argv[0] in ("show", "alarm"):
        try:
            with open(argv[1], encoding="utf-8") as fh:
                doc = json.load(fh)
            rows, when = doc["fleet"], age(time.time() - doc["measured_at"])
        except (OSError, ValueError, KeyError, TypeError) as exc:
            print(f"fleet-status: the measurement is unreadable: {exc}", file=sys.stderr)
            return 1
        if argv[0] == "show":
            only = argv[2] if len(argv) > 2 else ""
            print(table([r for r in rows if not only or r["host"] == only], when))
        elif red(rows):
            names = " · ".join(f"{r['host']} none ({r.get('why') or 'no answer'})" for r in red(rows))
            print(f"fleet roads: RED — {names} · measured {when} from {doc.get('from') or '?'}")
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
