#!/usr/bin/env python3
"""alarms.py — the loud alarms, one line per kind per machine, and the road for the ones nobody took.

    alarms.py list [--json]                     the open alarms, grouped (the command hall reads this)
    alarms.py show <gid>                        every line one group stands for
    alarms.py route [--older-min 60] [--max 8] [--dry-run]
                                                file a register row and wake the arm for each group nobody acted on

An alarm is a `notify` Rune of level HIGH or CRITICAL from the last 24 h that nobody acknowledged or silenced
(`hall.ack` · `hall.silence` · `hall.unack` Runes). Lines with the same words (numbers taken out) are one alarm;
alarms of one kind and level on one machine are one GROUP, which keeps every member. Nothing is dropped: an
idle-burn line under ALARM_IDLE_HIGH_PCT (5) percent of a core is listed as `low`, not counted as loud.

`route` files one row per group through bin/records/report-problem.sh, marked `[alarm:<gid>]`. A group with an
open or doing row carrying its mark, or any row found today, is not filed again.

Env: YMIR_HOME · ALARM_WINDOW_HOURS=24 · ALARM_IDLE_HIGH_PCT=5 · ALARM_NOW (test clock) · ALARM_REPORT (a test's
own script in place of report-problem.sh).
Exit: 0 done · 1 the Runes or a filing could not be read or written · 2 usage.
"""
# card:
#   id: alarm-groups
#   does: group the open loud alarms one line per kind per machine, and route the unacted ones to the problem register
#   when: too many alarms; alarm noise; dedupe alerts; which alarms are open; nobody acted on an alarm
#   run: bin/ward/alarms.py list
#   effect: read, write
#   test: bin/ward/tests/test_alarms.py
#   reason: notify.py and send.sh dedupe one line per hour at send time; nothing grouped or routed what stayed open
# end card
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LOUD = ("HIGH", "CRITICAL")
# The level is read where the command hall reads it (the first 80 characters), so a line it counts is never skipped
# here for having another header; HEAD only says which machine and what the body is.
LEVEL = re.compile(r"/(LOW|MEDIUM|HIGH|CRITICAL)\]")
HEAD = re.compile(r"^\[(?P<host>[^\]·]+?) · (?P<source>[\w-]+)/(?P<level>LOW|MEDIUM|HIGH|CRITICAL)\]\s*(?P<body>.*)$", re.S)
# The PR watcher's notices are news the pull-request list already carries, not alarms.
PR_NOTICE = re.compile(r"\]\s*(?:•\s*)?(?:new PR #\d+|PR #\d+ (?:still open after|left the queue))")
IDLE = re.compile(r"idle-burn: .*? averaged ([\d.]+)% of a core")


def now() -> float:
    return float(os.environ.get("ALARM_NOW") or time.time())


def home() -> str:
    out = os.environ.get("YMIR_HOME", "").strip()
    if out:
        return out
    try:
        out = subprocess.run(["bash", "-c", '. "$1/bin/vault/hoard-lib.sh" && ymir_home_root H && printf %s "$H"',
                              "-", ROOT], capture_output=True, text=True, timeout=15).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        out = ""
    if not out:
        raise SystemExit("alarms: no home resolved (set $YMIR_HOME)")
    return out


def alarm_key(text: str) -> str:
    """What makes two alarms the same alarm. The command hall computes the same key, so its acks match."""
    t = re.sub(r"\b[0-9a-f]{7,}\b", "#", str(text).lower())
    t = re.sub(r"\d+", "#", t)
    t = re.sub(r"\s+", " ", t).strip()[:160]
    return hashlib.sha1(t.encode()).hexdigest()[:12]


KINDS = (
    (r"^box-watch \S+: (idle-burn|budget|leak|swap-held|orphan):", lambda m: m.group(1)),
    (r"^box-watch \S+: load [\d.]+", lambda m: "load"),
    (r"^box-watch \S+: \d+ new processes or threads", lambda m: "process storm"),
    (r"^box-watch \S+: pid \d+ .*of a core", lambda m: "hot process"),
    (r"^box-watch \S+: \S+ has [\d.]+ GiB free", lambda m: "disk"),
    (r"^\S+ is in trouble — ([\w-]+):", lambda m: f"trouble: {m.group(1)}"),
    (r"^canary: (.+?) is broken", lambda m: f"canary: {m.group(1)}"),
    (r"^job failed \(rc=\d+\): (\S+)", lambda m: f"job failed: {os.path.basename(m.group(1))}"),
    (r"^Himinbjörg: tunnel ", lambda m: "tunnel down"),
    (r"^the desk on \S+: the desk lost", lambda m: "desk lost a hand"),
    (r"^more than \d+ (\w+) events", lambda m: f"event flood: {m.group(1)}"),
    (r"^(\S+\.sh) stopped at line", lambda m: f"script stopped: {m.group(1)}"),
)


def split_head(msg: str) -> tuple:
    """(machine, body) of a notify line; a line with another header keeps its whole text, machine unnamed."""
    m = HEAD.match(msg)
    return (m["host"].strip(), m["body"]) if m else ("unnamed machine", msg)


def kind_of(body: str) -> str:
    for pattern, name in KINDS:
        m = re.match(pattern, body)
        if m:
            return name(m)
    return ""


def rune_rows(path: str, tail_bytes: int = 4 << 20):
    with open(path, "rb") as fh:
        fh.seek(0, 2)
        size = fh.tell()
        start = max(0, size - tail_bytes)
        fh.seek(start)
        data = fh.read().decode("utf-8", "replace")
    lines = data.split("\n")
    for raw in lines[1 if start else 0:]:
        if not raw.startswith("{"):
            continue
        try:
            d = json.loads(raw)
            d["epoch"] = datetime.strptime(d["timestamp"], "%Y-%m-%dT%H:%M:%SZ").replace(
                tzinfo=timezone.utc).timestamp()
        except (ValueError, KeyError, TypeError):
            continue
        yield d


def muted(rows: list, t: float) -> set:
    state: dict = {}
    for r in rows:
        ev = r.get("event", "")
        if ev not in ("hall.ack", "hall.silence", "hall.unack"):
            continue
        kv = dict(re.findall(r"(\w+)=(\S+)", str(r.get("message", "")).split(" · ")[0]))
        key = kv.get("key")
        if not key:
            continue
        if ev == "hall.unack":
            state.pop(key, None)
        else:
            state[key] = float(kv["until"]) if kv.get("until", "").replace(".", "", 1).isdigit() else None
    return {k for k, until in state.items() if until is None or until > t}


def collect(path: str, t: float | None = None) -> dict:
    t = now() if t is None else t
    window = float(os.environ.get("ALARM_WINDOW_HOURS", "24")) * 3600
    idle_high = float(os.environ.get("ALARM_IDLE_HIGH_PCT", "5"))
    rows = list(rune_rows(path))
    quiet = muted(rows, t)
    members: dict = {}
    put_away, lines = set(), 0
    for r in rows:
        if r.get("event") != "notify" or t - r["epoch"] > window:
            continue
        msg = str(r.get("message", ""))
        lv = LEVEL.search(msg[:80])
        if not lv or lv.group(1) not in LOUD or PR_NOTICE.search(msg[:200]):
            continue
        lines += 1
        key = alarm_key(f"{r.get('actor', '')} {msg}")
        if key in quiet:
            put_away.add(key)
            continue
        host, body = split_head(msg)
        a = members.setdefault(key, {"key": key, "text": msg, "epoch": r["epoch"], "first": r["epoch"], "n": 0,
                                     "actor": str(r.get("actor", "")), "host": host,
                                     "level": lv.group(1), "body": body})
        a["n"] += 1
        a["first"] = min(a["first"], r["epoch"])
        if r["epoch"] >= a["epoch"]:
            a.update(epoch=r["epoch"], text=msg, body=body)
    groups: dict = {}
    low: list = []
    for a in members.values():
        idle = IDLE.search(a["body"])
        is_low = a["level"] == "HIGH" and bool(idle) and float(idle.group(1)) < idle_high
        kind = kind_of(a["body"])
        gid = hashlib.sha1(f"{a['host']}|{kind or a['key']}|{'low' if is_low else a['level']}".encode()).hexdigest()[:12]
        g = groups.get(gid)
        if g is None:
            g = groups[gid] = {"gid": gid, "machine": a["host"], "kind": kind or "single", "level": a["level"],
                               "low": is_low, "members": [], "count": 0, "occurrences": 0,
                               "first": a["first"], "last": a["epoch"], "text": a["text"]}
        g["members"].append({k: a[k] for k in ("key", "text", "epoch", "actor", "n")})
        g["count"] += 1
        g["occurrences"] += a["n"]
        g["first"] = min(g["first"], a["first"])
        if a["epoch"] >= g["last"]:
            g["last"], g["text"] = a["epoch"], a["text"]
    ordered = sorted(groups.values(), key=lambda g: (g["level"] != "CRITICAL", -g["last"]))
    for g in ordered:
        g["members"].sort(key=lambda x: -x["epoch"])
    low = [g for g in ordered if g["low"]]
    loud = [g for g in ordered if not g["low"]]
    return {"lines": lines, "alarms": len(members), "low_alarms": sum(g["count"] for g in low),
            "muted": len(put_away), "groups": loud, "low": low}


def runes_path() -> str:
    return os.path.join(home(), "hodd", "memory", "runes_audit.md")


def filed_marks(register: str, today: str) -> set:
    """The gids a register row already answers for: open or doing, or filed today."""
    marks = set()
    try:
        text = open(register, encoding="utf-8").read()
    except OSError:
        return marks
    for line in text.splitlines():
        m = re.search(r"\[alarm:([0-9a-f]{12})\]", line)
        if m and line.lstrip().startswith('"P-') and (
                re.search(r',"(open|doing)",', line) or f',"{today}",' in line):
            marks.add(m.group(1))
    return marks


def route(older_min: float, limit: int, dry: bool) -> int:
    t = now()
    doc = collect(runes_path(), t)
    register = os.path.join(home(), "hodd", "reports", "problems", "ymir.md")
    have = filed_marks(register, datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%d"))
    due = [g for g in doc["groups"] if t - g["first"] >= older_min * 60 and g["gid"] not in have]
    due.sort(key=lambda g: (g["level"] != "CRITICAL", g["first"]))
    door = os.environ.get("ALARM_REPORT") or os.path.join(ROOT, "bin", "records", "report-problem.sh")
    filed, failed = [], 0
    for g in due[:limit]:
        body = " ".join(split_head(g["text"])[1].split())[:220]
        more = f" (and {g['count'] - 1} more like it)" if g["count"] > 1 else ""
        what = f"[alarm:{g['gid']}] {g['machine']} {g['level']} {g['kind']}: {body}{more} — nobody acted in {older_min:g} min"
        if dry:
            print(f"would file: {what}")
            continue
        try:
            p = subprocess.run(["bash", door, "--page", "alarm-route", "--where", g["machine"], "--no-wake",
                                "--evidence", f"bin/ward/alarms.py show {g['gid']}", "--text", what],
                               capture_output=True, text=True, timeout=300)
        except (OSError, subprocess.TimeoutExpired) as exc:
            print(f"alarms: not filed {g['gid']}: {exc.__class__.__name__}", file=sys.stderr)
            failed += 1
            continue
        m = re.search(r"\bP-\d{4,}\b", p.stdout)
        if p.returncode == 0 and m:
            filed.append(f"{m.group(0)} {g['machine']} {g['kind']}")
        else:
            failed += 1
            print(f"alarms: not filed {g['gid']}: {(p.stderr or p.stdout).strip()[-200:]}", file=sys.stderr)
    if filed:
        left = len(due) - len(filed)
        line = (f"{len(filed)} alarm group(s) nobody acted on are now register rows, assign an agent to each: "
                + "; ".join(filed) + (f"; {left} more wait for the next run" if left else ""))
        w = subprocess.run(["bash", door, "--wake-only", "--text", line], capture_output=True, text=True, timeout=120)
        print(w.stdout.strip())
    print(f"alarms: due {len(due)} · filed {len(filed)} · failed {failed}")
    return 1 if failed else 0


def main(argv: list) -> int:
    p = argparse.ArgumentParser(prog="alarms.py")
    sub = p.add_subparsers(dest="verb", required=True)
    ls = sub.add_parser("list")
    ls.add_argument("--json", action="store_true")
    sh = sub.add_parser("show")
    sh.add_argument("gid")
    ro = sub.add_parser("route")
    ro.add_argument("--older-min", type=float, default=60)
    ro.add_argument("--max", type=int, default=8)
    ro.add_argument("--dry-run", action="store_true")
    a = p.parse_args(argv)
    try:
        if a.verb == "route":
            return route(a.older_min, a.max, a.dry_run)
        doc = collect(runes_path())
    except OSError as exc:
        print(f"alarms: the Runes could not be read ({exc.__class__.__name__}: {exc.filename})", file=sys.stderr)
        return 1
    if a.verb == "show":
        for g in doc["groups"] + doc["low"]:
            if g["gid"] == a.gid:
                print(f"{g['machine']} · {g['kind']} · {g['level']} · {g['count']} alarm(s), {g['occurrences']} line(s)")
                for x in g["members"]:
                    print(f"  ×{x['n']} {x['text']}")
                return 0
        print(f"alarms: no open group {a.gid} (acknowledged, or older than the window)")
        return 0
    if a.json:
        print(json.dumps(doc))
        return 0
    print(f"alarms: {len(doc['groups'])} loud group(s) standing for {doc['alarms'] - doc['low_alarms']} alarm(s) · "
          f"{doc['low_alarms']} low idle-burn · {doc['muted']} put away")
    for g in doc["groups"]:
        print(f"  {g['gid']} {g['machine']} · {g['kind']} ×{g['count']} · {g['level']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
