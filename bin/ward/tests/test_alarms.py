#!/usr/bin/env python3
"""alarms.py: grouping loses nothing, low idle-burn is quiet, and an unacted alarm becomes one register row."""
import json
import os
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.join(ROOT, "bin", "ward"))
import alarms  # noqa: E402

T = 1_800_000_000.0
FAILS = 0


def ok(cond, what):
    global FAILS
    print(("ok   " if cond else "FAIL ") + what)
    FAILS += 0 if cond else 1


def rune(event, message, ago=7200, actor="ward"):
    stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(T - ago))
    return json.dumps({"timestamp": stamp, "actor": actor, "event": event, "message": message})


def note(host, body, level="HIGH", ago=7200):
    return rune("notify", f"[{host} · ward/{level}] {body}", ago)


def idle(host, unit, pct, ago=7200):
    return note(host, f"box-watch {host}: idle-burn: {unit} (unit) averaged {pct}% of a core over 1 h (line 2%)", ago=ago)


lines = [
    idle("a", "one.service", 2.9), idle("a", "two.service", 12.0), idle("a", "three.service", 56.4),
    idle("b", "two.service", 12.0),
    note("a", "box-watch a: budget: mimir.service (unit) holds 325 MB against its budget of 320 MB"),
    note("a", "box-watch a: load 7.20 on 8 CPUs (line 6)", ago=9000),
    note("a", "box-watch a: load 9.20 on 8 CPUs (line 6)", ago=100),
    note("a", "canary: honcho is broken on a: honcho does not answer"),
    note("a", "canary: the arm is broken on a: the arm is held with session=none"),
    note("a", "something nobody classified"),
    note("a", "something else nobody classified"),
    note("a", "new PR #9 waiting"),
    note("a", "the desk lost a hand", level="LOW"),
    note("a", "box-watch a: load 1 on 8 CPUs (line 6)", ago=90000),   # outside the window
]
home = tempfile.mkdtemp()
os.makedirs(f"{home}/hodd/memory")
os.makedirs(f"{home}/hodd/reports/problems")
os.makedirs(f"{home}/hodd/identity")
RUNES = f"{home}/hodd/memory/runes_audit.md"


def write(rows):
    with open(RUNES, "w") as fh:
        fh.write("# runes\n" + "\n".join(rows) + "\n")


write(lines)
doc = alarms.collect(RUNES, T)
loud = {(g["machine"], g["kind"]): g for g in doc["groups"] if g["kind"] != "single"}
ok(loud[("a", "idle-burn")]["count"] == 2, "two loud idle-burn units on one machine are one line with a count of 2")
ok(("b", "idle-burn") in loud, "the same kind on another machine is its own line")
ok(loud[("a", "load")]["count"] == 1 and loud[("a", "load")]["occurrences"] == 2, "a line whose numbers change is one alarm, counted twice")
ok(("a", "canary: honcho") in loud and ("a", "canary: the arm") in loud, "two different broken things never share a line")
ok(sum(1 for g in doc["groups"] if g["kind"] == "single") == 2, "an unclassified alarm keeps its own line")
ok(doc["low_alarms"] == 1 and "one.service" in doc["low"][0]["text"], "idle-burn under 5% of a core is listed as low, not loud")
# nothing real hidden: every loud line inside the window is a member of exactly one group, loud or low
want = {alarms.alarm_key(f"ward {json.loads(x)['message']}") for x in lines[:11]}
got = [m["key"] for g in doc["groups"] + doc["low"] for m in g["members"]]
ok(sorted(got) == sorted(want), "every alarm is a member of exactly one group; none is dropped")
ok(len(doc["groups"]) < doc["alarms"], f"fewer lines than alarms ({len(doc['groups'])} < {doc['alarms']})")

# an ack puts exactly that alarm away, and the reason after the dot never changes the key
key = loud[("a", "idle-burn")]["members"][0]["key"]
write(lines + [rune("hall.silence", f"key={key} until={int(T + 100)} silenced 24 h · why key=ffff", ago=10, actor="valaskjalf")])
d2 = alarms.collect(RUNES, T)
ok(d2["muted"] == 1 and {(g["machine"], g["kind"]): g["count"] for g in d2["groups"]}[("a", "idle-burn")] == 1,
   "a silence puts away only the alarm it names")

odd = "⚠ forge/HIGH] a line with another header"
write([rune("notify", odd, actor="forge")])
d3 = alarms.collect(RUNES, T)
ok(d3["alarms"] == 1 and d3["groups"][0]["machine"] == "unnamed machine", "a loud line with another header is still counted")

# ── routing ──
write(lines)
register = f"{home}/hodd/reports/problems/ymir.md"
with open(register, "w") as fh:
    fh.write("row[0]{id,found,where,what,evidence,owner,state,plan,guard}:\n\n## CHANGE LOG\n")
sync = f"{home}/sync.sh"
open(sync, "w").write("exit 0\n")
woke = f"{home}/woke"
arm = f"{home}/arm.sh"
open(arm, "w").write(f'printf "%s\\n" "$*" >>{woke}\n')
env = dict(os.environ, YMIR_HOME=home, ALARM_NOW=str(T), PROBLEM_HOME_SYNC=sync, REPORT_ARM=arm)


def route(*extra):
    return subprocess.run([sys.executable, os.path.join(ROOT, "bin", "ward", "alarms.py"), "route", *extra],
                          env=env, capture_output=True, text=True)


def rows():
    return [x for x in open(register).read().splitlines() if x.strip().startswith('"P-')]


dry = route("--dry-run")
ok(dry.returncode == 0 and not rows(), "a dry run files nothing")
p = route("--max", "3")
ok(p.returncode == 0 and len(rows()) == 3, f"at most --max rows are filed a run ({len(rows())}) {p.stderr}")
ok(open(woke).read().count("\n") == 1, "one wake for the whole run")
route("--max", "50")
n = len(rows())
ok(n == len(doc["groups"]), f"the next run files the rest, one row per loud group ({n} of {len(doc['groups'])}); low is not filed")
route("--max", "50")
ok(len(rows()) == n, "an alarm with an open row is never filed twice")
ok(all("[alarm:" in r and "alarms.py show" in r for r in rows()), "each row carries its mark and its evidence command")
write([note("a", "something fresh", ago=600)])
before = len(rows())
route()
ok(len(rows()) == before, "an alarm younger than an hour is not routed")

# ── box-watch: a small idle-burn is a record, not a page ──
import importlib.util  # noqa: E402

spec = importlib.util.spec_from_file_location("box_watch", os.path.join(ROOT, "bin", "ward", "box-watch.py"))
bw = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bw)
ok(bw.severity({"signal": "idle-burn", "pct": 2.9}) == "MEDIUM", "idle-burn at 2.9% of a core is MEDIUM")
ok(bw.severity({"signal": "idle-burn", "pct": 56.4}) == "HIGH", "idle-burn at 56% of a core stays HIGH")
ok(bw.severity({"signal": "leak"}) == "HIGH", "every other signal stays HIGH")

sys.exit(1 if FAILS else 0)
