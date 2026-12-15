#!/usr/bin/env bash
# test_box_ledger.sh — the memory ledger and its four signals (plan 409 §4.1–4.2, 2026-12-11).
# Fenced: a fake /proc and a fake cgroup tree under one temp dir, a fake clock, a fake notice road, a fake units.yaml.
#
#   · a house program is found by its command line in any cgroup, and one line per program, unit and container is
#     appended to the ledger; a process that is not the house's is not
#   · leak: memory plus swap that rises at every check over the window is red, said once
#   · a program restarted inside the window, or one that falls back, is no leak; an agent is never a leak
#   · a program gaining an instance (a session more) starts a new history, so its summed memory is no leak
#   · budget: a unit over its `budget:` from units.yaml for 15 minutes is red; under it, quiet
#   · idle-burn: a unit averaging over the line of a core is red; BOX_IDLE_EXEMPT keeps it quiet
#   · swap-held: more in swap than in memory, over the line, for an hour is red
#   · what the operator switched off is `off`, never rung; switched off yet running is said once
#   · a new ISO week compresses the last week's ledger beside it
#   · the ledger samples every BOX_LEDGER_MINUTES, not every minute
#   · budget lines: read from units.yaml and app.yaml, "no budget" when absent, "invalid" (and never applied) when
#     malformed; an app's budget covers its units; `units.sh ceilings` is a dry run at 2x and 3x that writes nothing
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/box-ledger.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
python3 - "$ROOT" "$TMP" <<'PY'
import gzip, json, os, subprocess, sys, time
root, tmp = sys.argv[1], sys.argv[2]
W = os.path.join(root, "bin", "ward", "box-watch.py")
HZ = os.sysconf("SC_CLK_TCK")
P, C, H = (os.path.join(tmp, d) for d in ("proc", "cg", "home"))
AT = "@"
U = f"user.slice/user-1000.slice/user{AT}1000.service"
os.makedirs(os.path.join(H, "config"), exist_ok=True)
fails = 0


def ok(cond, what, detail=""):
    global fails
    print(("ok    " if cond else "FAIL  ") + what)
    if not cond:
        fails += 1
        if detail:
            print("      " + str(detail)[:600])


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(text)


def proc(pid, cmd, rss_mb, swap_mb, ticks, start, cgroup):
    d = os.path.join(P, str(pid))
    write(os.path.join(d, "stat"), f"{pid} (x) S 1 {pid} {pid} 0 -1 0 0 0 0 0 {ticks} 0 0 0 20 0 1 0 {start} 0 0\n")
    write(os.path.join(d, "cmdline"), cmd.replace(" ", "\0"))
    write(os.path.join(d, "status"), f"Name:\tx\nVmRSS:\t{int(rss_mb * 1024)} kB\nVmSwap:\t{int(swap_mb * 1024)} kB\n")
    write(os.path.join(d, "cgroup"), f"0::/{cgroup}\n")


def unit(path, anon_mb, swap_mb, usec, procs=()):
    d = os.path.join(C, path)
    write(os.path.join(d, "memory.current"), str(int((anon_mb + 10) * 1024 * 1024)))
    write(os.path.join(d, "memory.stat"), f"anon {int(anon_mb * 1024 * 1024)}\nfile 10485760\n")
    write(os.path.join(d, "memory.swap.current"), str(int(swap_mb * 1024 * 1024)))
    write(os.path.join(d, "memory.peak"), str(int((anon_mb + 50) * 1024 * 1024)))
    write(os.path.join(d, "cpu.stat"), f"usage_usec {int(usec)}\n")
    write(os.path.join(d, "cgroup.procs"), "".join(f"{p}\n" for p in procs))


def reset():
    import shutil
    for d in (P, C, os.path.join(H, "state")):
        shutil.rmtree(d, ignore_errors=True)
    os.makedirs(P)
    write(os.path.join(P, "stat"), "cpu  1 1 1 1\ncpu0 1\nprocesses 1000\n")
    write(os.path.join(P, "loadavg"), "0.10 0.10 0.10 1/100 1\n")
    write(os.path.join(P, "meminfo"), "MemTotal: 1000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
    for f in ("sent",):
        try:
            os.remove(os.path.join(tmp, f))
        except OSError:
            pass


write(os.path.join(tmp, "notify"), f'#!/bin/sh\nprintf "%s\\n" "$*" >>"{tmp}/sent"\n')
os.chmod(os.path.join(tmp, "notify"), 0o755)
# the operator's own list is read BEFORE the repository's, so a seat names its own programs (here: an agent session)
write(os.path.join(H, "config", "house-programs.txt"),
      "agent-session   agent   (?:^|/)agent-session(?:\\s|$)\n")
write(os.path.join(tmp, "units.yaml"),
      "units:\n  - name: svc\n    budget: { memory_mb: 100, idle_cpu_pct: 50 }\n  - name: idle\n")
ENV = {**os.environ, "YMIR_HOME": H, "BOX_PROC_ROOT": P, "BOX_CGROUP_ROOT": C, "BOX_STATE": os.path.join(tmp, "state.json"),
       "BOX_SAMPLE_SECONDS": "0", "BOX_NOTIFY": os.path.join(tmp, "notify"), "BOX_UNITS_YAML": os.path.join(tmp, "units.yaml"),
       "YMIR_APPS_HOME": os.path.join(tmp, "no-apps"), "BOX_LEAK_HOURS": "1", "BOX_IDLE_HOURS": "1",
       "BOX_DISK_PATHS": tmp, "BOX_DISK_FREE_GIB": "0",
       "GIMLE_SWITCH_DIR": os.path.join(tmp, "switched-off"), "GIMLE_SERVICES_FILE": os.path.join(H, "config", "gimle-services.yaml")}
T0 = 1797000000  # a Tuesday


def run(t, mode="check", **env):
    r = subprocess.run([sys.executable, W, *mode.split()], env={**ENV, "BOX_NOW": str(t), **env},
                       capture_output=True, text=True, timeout=60)
    return r.stdout + r.stderr


def sent():
    try:
        return open(os.path.join(tmp, "sent")).read()
    except OSError:
        return ""


def ledger():
    try:
        return [json.loads(l) for l in open(os.path.join(H, "state", "ward", "mem-ledger.jsonl"))]
    except OSError:
        return []


HOUSE = "/usr/bin/python3 /opt/ymir-runtime/bin/bridge/bridge.py --serve"
PANE = "user.slice/user-1000.slice/user" + AT + "1000.service/app.slice/some-terminal.scope"

# ── 1 · the ledger finds a house program by its command line, in a cgroup no unit of ours owns ────────────────────
reset()
proc(100, HOUSE, 300, 0, 0, 500, PANE)
proc(101, "/usr/bin/vim notes.txt", 50, 0, 0, 500, PANE)
unit(f"{U}/app.slice/svc.service", 60, 0, 0, [200])
unit("system.slice/docker-0123456789abcdef0123.scope", 40, 0, 0)
out = run(T0)
rows = ledger()
names = {(r["kind"], r["name"]) for r in rows}
ok(("program", "bin/bridge/bridge.py") in names, "a house program is found by its command line, in a terminal's cgroup", rows)
ok(not any("vim" in r["name"] for r in rows), "a process that is not the house's is not in the ledger")
ok(("unit", "svc.service") in names and ("container", "container 0123456789ab") in names,
   "every unit and container has its line", names)
r = next(r for r in rows if r["name"] == "svc.service")
ok(r.get("anon_mb") == 60.0 and r.get("peak_mb") == 110.0 and r.get("scope") == "user" and r.get("host"),
   "a unit's line carries memory, anonymous memory, peak, swap, CPU and the host", r)
run(T0 + 60)
ok(len(ledger()) == len(rows), "a minute later nothing is sampled (every BOX_LEDGER_MINUTES, default 5)")

# ── 2 · leak: up at every check over the window, said once ───────────────────────────────────────────────────────
reset()
for i in range(13):  # 0 … 60 min, every 5 min: 300 → 360 MB
    proc(100, HOUSE, 300 + 5 * i, 0, 0, 500, PANE)
    proc(102, "/opt/agent-session --resume", 200 + 20 * i, 0, 0, 500, PANE)
    run(T0 + 300 * i)
ok("leak: bin/bridge/bridge.py (program) grew 300 → 320 → 340 → 360 MB" in sent(), "a steady rise over the window is a leak",
   sent())
ok("agent-session" not in sent(), "an agent's growth is never called a leak (it is the lanes' number)")
proc(100, HOUSE, 366, 0, 0, 500, PANE)
run(T0 + 300 * 13)
ok(sent().count("--key box-watch:") == 1, "a leak that stays red is said once", sent())

# ── 3 · a restart inside the window, or a fall back, is no leak ───────────────────────────────────────────────────
reset()
for i in range(13):
    proc(100, HOUSE, 300 + 5 * i, 0, 0, 500 if i < 6 else 900, PANE)   # restarted at minute 30
    run(T0 + 300 * i)
ok("leak:" not in sent(), "a program restarted inside the window is no leak", sent())
reset()
for i in range(13):
    proc(100, HOUSE, 300 + 5 * i if i != 9 else 250, 0, 0, 500, PANE)   # fell back at minute 45
    run(T0 + 300 * i)
ok("leak:" not in sent(), "a program whose memory fell back is no leak", sent())
reset()
for i in range(13):  # the sum rises 10 MB a sample, but only because one more instance joined each sample
    proc(100, HOUSE, 300, 0, 0, 500, PANE)
    for j in range(i):
        proc(200 + j, HOUSE, 10, 0, 0, 500, PANE)
    run(T0 + 300 * i)
ok("leak:" not in sent(), "a program gaining an instance (one per session) is no leak: no instance grew", sent())

# ── 4 · budget, from units.yaml ───────────────────────────────────────────────────────────────────────────────────
reset()
for i in range(5):
    unit(f"{U}/app.slice/svc.service", 150, 0, 0)
    run(T0 + 300 * i)
ok("budget: svc.service (unit) holds 150 MB against its budget of 100 MB, for 15 min" in sent(),
   "a unit over its declared budget for 15 minutes is red", sent())
reset()
for i in range(5):
    unit(f"{U}/app.slice/svc.service", 90, 0, 0)
    run(T0 + 300 * i)
ok("budget:" not in sent(), "under its budget, quiet")

# ── 5 · idle-burn ─────────────────────────────────────────────────────────────────────────────────────────────────
reset()
for i in range(13):
    unit(f"{U}/app.slice/idle.service", 30, 0, i * 300 * 1e6 * 0.05)   # 5 % of a core
    run(T0 + 300 * i)
ok("idle-burn: idle.service (unit) averaged 5.0% of a core over 1 h" in sent(), "a unit burning 5% of a core for an hour is red",
   sent())
reset()
for i in range(13):
    unit(f"{U}/app.slice/idle.service", 30, 0, i * 300 * 1e6 * 0.05)
    run(T0 + 300 * i, BOX_IDLE_EXEMPT="idle.service")
ok("idle-burn" not in sent(), "BOX_IDLE_EXEMPT keeps a unit that works by design quiet")
reset()
os.makedirs(os.path.join(P, "200", "fd"), exist_ok=True)
for n, ino in (("3", "11"), ("4", "12")):
    link = os.path.join(P, "200", "fd", n)
    if not os.path.islink(link):
        os.symlink(f"socket:[{ino}]", link)
write(os.path.join(P, "net", "tcp"), "header\n"
      "0: 0100007F:1F90 00000000:0000 0A 0 0 0 0 0 11\n"
      "1: 0100007F:1F90 0100007F:D000 01 0 0 0 0 0 12\n")
for i in range(13):
    unit(f"{U}/app.slice/idle.service", 30, 0, i * 300 * 1e6 * 0.05, [200])
    run(T0 + 300 * i)
ok("idle-burn" not in sent(), "a unit somebody is connected to is in use, not burning idle (plan 430)", sent())
os.remove(os.path.join(P, "net", "tcp"))
reset()
for i in range(13):
    unit(f"{U}/app.slice/svc.service", 30, 0, i * 300 * 1e6 * 0.05)   # its budget says idle_cpu_pct: 50
    run(T0 + 300 * i)
ok("idle-burn" not in sent(), "a budget's idle_cpu_pct is the unit's own line")

# ── 6 · swap-held ─────────────────────────────────────────────────────────────────────────────────────────────────
reset()
for i in range(13):
    proc(100, HOUSE, 40, 300, 0, 500, PANE)
    run(T0 + 300 * i)
ok("swap-held: bin/bridge/bridge.py (program) holds 300 MB in swap against 40 MB in memory, for 1 h" in sent(),
   "more in swap than in memory for an hour is red", sent())

# ── 7 · the operator's switch (plan 404) ──────────────────────────────────────────────────────────────────────────
reset()
os.makedirs(os.path.join(H, "state"), exist_ok=True)
write(os.path.join(H, "state", "desk-switches.json"), json.dumps({"services": [{"service": "svc", "state": "off", "by": "x"}]}))
for i in range(5):
    unit(f"{U}/app.slice/svc.service", 150, 0, 0)
    run(T0 + 300 * i)
ok("budget:" not in sent(), "a unit the desk switched off never rings its budget", sent())
ok(sent().count("svc.service was switched off, yet it is running") == 1, "switched off yet running is said once", sent())
out = run(T0 + 300 * 5, "read")
ok("off   budget: svc.service" in out, "read shows the switched-off finding as off", out)
reset()
for i in range(5):
    unit(f"{U}/app.slice/svc.service", 150, 0, 0)
    run(T0 + 300 * i, BOX_OFF="svc")
ok("budget:" not in sent(), "BOX_OFF in box-watch.env is the same switch")
# what Gimlé's desk really writes (bin/gimle-svc): a mark per switched-off service, named by its row in the desk's list
reset()
os.remove(os.path.join(tmp, "state.json"))  # what was already said outlives reset()
write(os.path.join(H, "config", "gimle-services.yaml"), "services:\n  - { name: drawing, label: Drawing, units: [svc.service] }\n")
write(os.path.join(tmp, "switched-off", "drawing"), "2026-12-14T10:00:00+0100\n")
for i in range(5):
    unit(f"{U}/app.slice/svc.service", 150, 0, 0)
    run(T0 + 300 * i)
ok("budget:" not in sent(), "a unit of a service switched off at Gimlé's desk never rings its budget", sent())
ok(sent().count("svc.service was switched off, yet it is running") == 1, "and switched off yet running is said once", sent())
os.remove(os.path.join(tmp, "switched-off", "drawing"))

# ── 8 · the week turns: last week is compressed beside the new file ──────────────────────────────────────────────
reset()
proc(100, HOUSE, 300, 0, 0, 500, PANE)
run(T0)
run(T0 + 7 * 86400)
d = os.path.join(H, "state", "ward")
gz = [f for f in os.listdir(d) if f.startswith("mem-ledger-") and f.endswith(".jsonl.gz")]
ok(len(gz) == 1 and len(ledger()) == 1, "a new ISO week compresses the last week's ledger and starts a new one", os.listdir(d))
if gz:
    ok(len(gzip.open(os.path.join(d, gz[0])).read().splitlines()) == 1, "the compressed week keeps every line")

# ── 9 · the ledger's own view ─────────────────────────────────────────────────────────────────────────────────────
out = run(T0 + 7 * 86400, "ledger bin/bridge/bridge.py")
ok('"program:bin/bridge/bridge.py","300"' in out, "box-watch.py ledger <name> shows the program's line", out)

# ── 10 · budget lines (plan 409 §4.3) and the ceilings, as a dry run only (§4.4) ──────────────────────────────────
apps = os.path.join(tmp, "apps")
write(os.path.join(apps, "widget", "current", "app.yaml"),
      "name: widget\nunits: [widget-hall.service]\nbudget: { memory_mb: 120 }\n")
write(os.path.join(apps, "gadget", "current", "app.yaml"), "name: gadget\nunits: [gadget.service]\n")
write(os.path.join(tmp, "units-bad.yaml"),
      "units:\n  - name: svc\n    budget: { memory_mb: 100, idle_cpu_pct: 50 }\n  - name: idle\n"
      "  - name: loud\n    budget: { memory_mb: lots }\n")
benv = {"YMIR_APPS_HOME": apps, "BOX_UNITS_YAML": os.path.join(tmp, "units-bad.yaml")}
out = run(T0, "budgets", **benv)
ok('"svc","unit","100","50","budget"' in out, "a unit's budget line is read from units.yaml", out)
ok('"idle","unit","-","-","no budget"' in out and '"gadget","app","-","-","no budget"' in out,
   "a unit or app with no line is reported as no budget, never guessed", out)
ok('"loud","unit"' in out and "invalid: memory_mb must be a positive number" in out,
   "a malformed budget line is named invalid", out)
ok('"widget","app","120","-","budget"' in out and "2 of 5 declare a budget" in out, "an app's app.yaml budget is read", out)
reset()
for i in range(5):
    unit(f"{U}/app.slice/widget-hall.service", 150, 0, 0)
    unit(f"{U}/app.slice/loud.service", 900, 0, 0)
    run(T0 + 300 * i, **benv)
ok("budget: widget-hall.service (unit) holds 150 MB against its budget of 120 MB" in sent(),
   "an app's budget covers the units it owns", sent())
ok("loud.service" not in sent(), "an invalid budget is never applied")
udir = os.path.join(tmp, "unit-dir")
os.makedirs(udir, exist_ok=True)
r = subprocess.run(["bash", os.path.join(root, "bin", "engine", "units.sh"), "ceilings"], capture_output=True, text=True,
                   env={**ENV, **benv, "YMIR_UNIT_DIR": udir, "YMIR_UNITS_NO_SYSTEMCTL": "1"}, timeout=60)
c = r.stdout + r.stderr
ok('"svc.service","unit","MemoryHigh=200M","MemoryMax=300M"' in c and '"widget-hall.service","app","MemoryHigh=240M","MemoryMax=360M"' in c,
   "units.sh ceilings shows MemoryHigh at 2x and MemoryMax at 3x the budget", c)
ok('"idle.service","unit","-","-","no budget, so no ceiling"' in c, "no budget, no ceiling")
ok("dry run: nothing is written" in c and not os.listdir(udir), "the ceilings are a dry run: no unit file is written", c)

# ── 11 · the weekly letter (plan 409 §4.5): prose from the ledger, last week's compressed file included ────────────
reset()
lw = os.path.join(H, "state", "ward")
os.makedirs(lw, exist_ok=True)


def sample(t, name, mem, cpu, gen=1, kind="program", swap=0):
    return json.dumps({"t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t)), "host": "seat", "kind": kind,
                       "name": name, "mem_mb": mem, "swap_mb": swap, "cpu_s": cpu, "gen": gen}) + "\n"


with gzip.open(os.path.join(lw, "mem-ledger-2000-W01.jsonl.gz"), "wt") as fh:
    fh.write(sample(T0 - 5 * 86400, "grower", 100, 10))
    fh.write(sample(T0 - 30 * 86400, "ancient", 9000, 1))
write(os.path.join(lw, "mem-ledger.jsonl"),
      sample(T0 - 86400, "grower", 250, 20) + sample(T0 - 3600, "grower", 300, 5, gen=2)
      + sample(T0, "grower", 310, 8, gen=2) + sample(T0, "svc.service", 130, 1, kind="unit") + "not json\n")
out = run(T0, "letter", **benv)
ok("grower: 310 MB at its highest" in out and "13 CPU seconds" in out,
   "the letter names the top programs; a restart does not count CPU backwards", out)
ok("What grew: grower, from 100 to 310 MB" in out, "what grew over the week is named, across the compressed file", out)
ok("svc.service holds 130 MB against a budget of 100 MB" in out, "what is over budget is named", out)
ok("ancient" not in out, "a sample older than the window is left out", out)
reset()
ok("no sample" in run(T0, "letter", **benv), "an empty ledger says so")

# ── 12 · the shipped register: the budgets measured at rest are declared, and none is invalid ─────────────────────
out = run(T0, "budgets", YMIR_APPS_HOME=os.path.join(tmp, "no-apps"), BOX_UNITS_YAML=os.path.join(root, "config", "units.yaml"))
for who in ("gna-desk", "mcp-gateway", "ratatoskr-relay", "door-ward", "ymir-canary"):
    ok(any(line.strip().startswith(f'"{who}","unit",') and '"budget"' in line for line in out.splitlines()),
       f"{who} declares a budget in config/units.yaml")
ok("invalid:" not in out, "no shipped budget line is invalid", out)

print(f"box-ledger: {'FAILED' if fails else 'all passed'}")
sys.exit(1 if fails else 0)
PY
