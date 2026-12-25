#!/usr/bin/env python3
"""box-watch.py — the box watch: the machine says it is drowning before it is asked (2026-12-03).

Run once a minute (the `box-watch` timer in config/units.yaml). Each run reads /proc and the disks, keeps a
small state file, and when a line is crossed it names the culprit — pid, command, how long, how much — and the
exact command that would stop it, on the house's notice road (bin/notify/send.sh, HIGH: the arm, the desk,
Telegram). IT NEVER KILLS. A signal that stays red is said once; one that clears and turns red again is news.

    box-watch.py [check]          one run: read, compare, notify what turned red; exit 0 (the notice is the signal:
                                  a unit that "fails" every minute would be one more red row in systemctl --failed)
    box-watch.py read [--json]    the reading only, nothing kept, nothing sent
    box-watch.py check --dry-run  print the notices instead of sending them
    box-watch.py ledger [<name>]  the memory ledger's view: who holds what, the trend, and what is red or off
    box-watch.py letter           the week in prose: most memory, most CPU, what grew, what is over budget
    box-watch.py budgets          every unit and app with its declared budget, or "no budget" (plan 409 §4.3)

Signals (thresholds are the operator's, in <home>/config/box-watch.env; the defaults below are counsel):
    forks     new processes or threads a second, 1 s sample BOX_FORKS_PER_SEC=300, at every run for
              BOX_FORKS_MINUTES=10; a burst of the compositor or the bar (BOX_BURST_EXEMPT) is not red
              (the culprit: the cgroup burning the most CPU, and the command it keeps starting)
    load      1-minute load against the CPU count           BOX_LOAD_PER_CPU=0.75
    swap      swap in use                                   BOX_SWAP_GIB=16
    hot       one process at or above a share of one core   BOX_HOT_PCT=80, for BOX_HOT_MINUTES=10
    orphan    a process whose terminal session is gone      BOX_ORPHAN_PCT=5 (CPU it burns to count)
              (it holds a tty, and its session leader no longer exists: the window closed, the work kept on)
    disk      free space on each path                       BOX_DISK_FREE_GIB=50, BOX_DISK_PATHS="/"
    disk_low  free space under the paging line              BOX_DISK_PAGE_GIB=25 (key disk_low:<path>)
    full-soon a path that fills within this many hours      BOX_DISK_FULL_HOURS=2, from its last 30 min
    heat      CPU or GPU at or above BOX_TEMP_C=90 for BOX_HEAT_MINUTES=10, with the power cap's watts
The tier of each is the alarm table's (config/alarm-tiers.yaml): disk_low, full-soon and heat page; the rest
wait for the morning digest (plan 430).

The memory ledger (plan 409 §4.1–4.2, bin/ward/box_ledger.py): every BOX_LEDGER_MINUTES=5, memory, swap and CPU of
every house program (matched by command line, config/house-programs.txt), unit and container, appended to
<home>/state/ward/mem-ledger.jsonl (rotated weekly), and four more signals, each rung once:
    leak      memory plus swap up BOX_LEAK_MB=50 over BOX_LEAK_HOURS=6, rising at BOX_LEAK_CHECKS=3 checks
    budget    over its declared budget (`budget:` in config/units.yaml or app.yaml) for BOX_BUDGET_MINUTES=15
    idle-burn BOX_IDLE_CPU_PCT=2 of a core or more averaged over BOX_IDLE_HOURS=1 (BOX_IDLE_EXEMPT names exceptions);
              HIGH only from BOX_IDLE_HIGH_PCT=5, under it MEDIUM (a record, no page)
    swap-held more in swap than in memory and at least BOX_SWAP_HELD_MB=200, for BOX_SWAP_HELD_MINUTES=60
What the operator switched off (BOX_OFF, or the desk's own switch: desk_switch.py) is `off`, never red (plan 404).

Why (2026-12-03, a dev box): two app launch loops and two self-matching helper shells made about 1,400
processes a second for hours, load 16 to 20, 72 GB of swap, and nobody was told until the shell would not
open. Every number here was on the box; nothing said it.

Test seams: BOX_PROC_ROOT (a fake /proc), BOX_STATE (the state file), BOX_NOW (the clock), BOX_SAMPLE_SECONDS,
BOX_CGROUP_ROOT (a fake cgroup tree), BOX_NOTIFY (a command given --key and --message instead of send.sh).
Exit: check — 0 done, 2 usage · read — 0 nothing red, 1 a signal is red, 2 usage.
"""
# card:
#   id: box-watch
#   does: watch fork rate, load, swap, hot and orphaned processes and free disk, and name the culprit with its stop command
#   when: the machine is drowning; read fork rate, load, swap, hot processes and disk, and name the culprit
#   run: bin/ward/box-watch.py read
#   effect: read, network
#   test: bin/ward/tests/test_box_watch.sh
#   reason: trouble.sh reads the house's state (pin, errands, questions); nothing read the machine's own pressure
# end card
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(HERE, "garmr"))
sys.path.insert(0, HERE)
import box_ledger  # noqa: E402 — the memory ledger (plan 409), beside this file

DEFAULTS = {
    "BOX_FORKS_PER_SEC": "300", "BOX_LOAD_PER_CPU": "0.75", "BOX_SWAP_GIB": "16",
    "BOX_HOT_PCT": "80", "BOX_HOT_MINUTES": "10", "BOX_ORPHAN_PCT": "5",
    "BOX_DISK_FREE_GIB": "50", "BOX_DISK_PATHS": "/", "BOX_SAMPLE_SECONDS": "1",
    "BOX_DISK_PAGE_GIB": "25", "BOX_DISK_FULL_HOURS": "2",
    "BOX_FORKS_MINUTES": "10", "BOX_BURST_EXEMPT": "hyprland|waybar|quickshell|omarchy-shell|gnome-shell|kwin",
    "BOX_TEMP_C": "90", "BOX_HEAT_MINUTES": "10",
    **box_ledger.DEFAULTS,
}
GIB = 1024 ** 3


def home() -> str:
    try:
        import common  # bin/ward/garmr/common.py — the one resolver of the home in Python
        return common.ymir_home()
    except Exception:
        return os.path.expanduser(os.environ.get("YMIR_HOME", ""))


def settings() -> dict:
    cfg = dict(DEFAULTS)
    path = os.path.join(home(), "config", "box-watch.env") if home() else ""
    if path and os.path.isfile(path):
        for line in open(path, encoding="utf-8"):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip().strip("\"'")
    for k in DEFAULTS:
        if k in os.environ:
            cfg[k] = os.environ[k]
    return cfg


def proc_root() -> str:
    return os.environ.get("BOX_PROC_ROOT", "/proc")


def now() -> float:
    return float(os.environ.get("BOX_NOW") or time.time())


def read(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            return handle.read()
    except OSError:
        return ""


def forks_total() -> int:
    for line in read(os.path.join(proc_root(), "stat")).splitlines():
        if line.startswith("processes "):
            return int(line.split()[1])
    return 0


def cpu_count() -> int:
    n = sum(1 for line in read(os.path.join(proc_root(), "stat")).splitlines()
            if line.startswith("cpu") and line[3:4].isdigit())
    return n or (os.cpu_count() or 1)


def procs() -> dict[int, dict]:
    out = {}
    root = proc_root()
    try:
        names = os.listdir(root)
    except OSError:
        return out
    for name in names:
        if not name.isdigit():
            continue
        stat = read(os.path.join(root, name, "stat"))
        if not stat or ")" not in stat:
            continue
        comm = stat[stat.find("(") + 1:stat.rfind(")")]
        f = stat[stat.rfind(")") + 2:].split()
        try:
            out[int(name)] = {
                "pid": int(name), "comm": comm, "ppid": int(f[1]), "sid": int(f[3]), "tty": int(f[4]),
                "ticks": int(f[11]) + int(f[12]), "start": int(f[19]),
            }
        except (IndexError, ValueError):
            continue
    return out


def cmdline(pid: int) -> str:
    raw = read(os.path.join(proc_root(), str(pid), "cmdline"))
    return raw.replace("\0", " ").strip()[:160] or "?"


def cgroup_root() -> str:
    return os.environ.get("BOX_CGROUP_ROOT", "/sys/fs/cgroup")


# Units a stop line must never name: stopping them ends the desktop or the session, not the culprit.
SESSION_UNITS = ("user@", "session-", "wayland-wm@", "graphical-session", "dbus", "pipewire", "wireplumber",
                 "init.scope", "systemd-")


def cgroup_of(pid: int) -> str:
    for line in read(os.path.join(proc_root(), str(pid), "cgroup")).splitlines():
        if line.startswith("0::"):
            return line[3:]
    return ""


def stop_for_cgroup(path: str, pid: int | None) -> str:
    """The exact command that would stop it, never a desktop or session unit.

    A unit is named only when the culprit is (nearly) all it holds; otherwise the pid itself."""
    unit = path.rstrip("/").rsplit("/", 1)[-1]
    if unit.endswith(".service") and not unit.startswith(SESSION_UNITS):
        held = read(os.path.join(cgroup_root(), path.lstrip("/"), "cgroup.procs")).split()
        if pid is None or len(held) <= 3:
            return f"{'systemctl --user' if '/user@' in path else 'sudo systemctl'} stop {unit}"
    return f"kill {pid}" if pid else "(no single process to stop — see the unit above)"


def stop_command(pid: int) -> str:
    return stop_for_cgroup(cgroup_of(pid), pid)


def ssh_origin(pid: int) -> str:
    """The remote address of the ssh session that started this process, read from its own environment ("" if none)."""
    raw = read(os.path.join(proc_root(), str(pid), "environ"))
    for item in raw.split("\0"):
        if item.startswith("SSH_CONNECTION="):
            return item.split("=", 1)[1].split(" ")[0]
    return ""


def fleet_name(address: str) -> str:
    """The fleet's name for a machine, from its registry; an address that is not in it is 'a remote machine'.
    The address itself is never printed (it is not for a message)."""
    try:
        import json
        hosts = (json.load(open(os.path.join(home(), "hodd", "data", "fleet.json"), encoding="utf-8")).get("hosts") or {})
        for name, row in hosts.items():
            if address and address in (row.get("lan"), row.get("tailnet")):
                return name
    except (OSError, ValueError, AttributeError):
        pass
    return "a remote machine"


def seat_for_machine(machine: str) -> str:
    """The primary seat on a machine, from the home's seats roster; empty when unknown."""
    try:
        lines = open(os.path.join(home(), "hodd", "identity", "seats.yaml"), encoding="utf-8").read().splitlines()
    except OSError:
        return ""
    in_seats = False
    current = ""
    for line in lines:
        if line.startswith("seats:"):
            in_seats = True
            continue
        if not in_seats:
            continue
        if line and not line.startswith(" "):
            break
        m = line.rstrip()
        if m.startswith("  ") and not m.startswith("   ") and m.endswith(":"):
            current = m.strip()[:-1].strip()
            continue
        if current == machine and m.lstrip().startswith("primary:"):
            value = m.split("primary:", 1)[1].strip().strip("'\"")
            return value
    return ""


def seat_for_process(pid: int) -> str:
    """A seat name carried in the ssh session's own environment, if the caller exported one."""
    raw = read(os.path.join(proc_root(), str(pid), "environ"))
    for item in raw.split("\0"):
        if item.startswith("YMIR_SEAT=") or item.startswith("YMIR_SEAT_NAME="):
            value = item.split("=", 1)[1].strip()
            if value:
                return value
    return ""


def load_sender(before: dict, after: dict, span: float) -> str:
    """Who sent the work that makes the load (P-0185): the busiest ssh origin, its seat and cores, or niced builds.

    A line that only says `load 20` sent the helm after the machine when another seat had placed the work here over
    ssh, past this machine's governor. It names the machine, the seat that sent it (from YMIR_SEAT on the session or
    the primary seat in the home's seats roster), how many cores of work were sent, and the busiest program."""
    if span <= 0:
        return ""
    hz = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
    cores: dict[str, float] = {}
    top: dict[str, tuple[float, str]] = {}
    seats: dict[str, str] = {}
    niced = 0.0
    total = 0.0
    for pid, now_p in after.items():
        was = before.get(pid)
        if not was or was.get("start") != now_p["start"]:
            continue
        used = (now_p["ticks"] - was["ticks"]) / hz / span
        if used <= 0:
            continue
        total += used
        stat = read(os.path.join(proc_root(), str(pid), "stat"))
        try:
            if int(stat[stat.rfind(")") + 2:].split()[16]) > 0:
                niced += used
        except (IndexError, ValueError):
            pass
        origin, hop = "", pid
        for _ in range(8):  # the shell that ssh started is a few parents up
            origin = ssh_origin(hop)
            parent = after.get(hop, {}).get("ppid", 0)
            if origin or parent <= 1:
                break
            hop = parent
        if origin:
            cores[origin] = cores.get(origin, 0.0) + used
            if not seats.get(origin):
                seats[origin] = seat_for_process(hop)
            if used > top.get(origin, (0.0, ""))[0]:
                top[origin] = (used, now_p["comm"])
    if cores:
        origin = max(cores, key=cores.get)
        if cores[origin] >= 1.0:
            machine = fleet_name(origin)
            seat = seats.get(origin) or (seat_for_machine(machine) if machine != "a remote machine" else "")
            who = f"{machine} (seat {seat})" if seat else machine
            return (f"; {cores[origin]:.1f} cores were sent from {who} over ssh "
                    f"(busiest: {top[origin][1]})")
    if total >= 1.0 and niced / total >= 0.5:
        return f"; {niced:.1f} of {total:.1f} busy cores are niced work (a build under build-nice)"
    return ""


def cgroup_usage() -> dict[str, int]:
    """usage_usec of every LEAF cgroup (cgroup v2 keeps processes only in leaves; a parent only sums them)."""
    out = {}
    root = cgroup_root()
    for here, dirs, files in os.walk(root):
        if here == root or dirs or "cpu.stat" not in files:
            continue
        for line in read(os.path.join(here, "cpu.stat")).splitlines():
            if line.startswith("usage_usec "):
                out[os.path.relpath(here, root)] = int(line.split()[1])
    return out


def storm_culprit(cg_before: dict, cg_after: dict, seconds: float, before: dict) -> str:
    """The cgroup burning the most CPU in the sample, and what it keeps starting.

    Most of a fork storm lives a few milliseconds, too short for a /proc snapshot; the cgroup still counts
    its CPU, and its cgroup.procs, read fast, shows the command the storm repeats."""
    deltas = {k: v - cg_before.get(k, v) for k, v in cg_after.items()}
    if not deltas or seconds <= 0:
        return ""
    top = max(deltas, key=deltas.get)
    pct = 100.0 * deltas[top] / 1e6 / seconds
    if pct <= 0:
        return ""
    counts: dict[str, int] = {}
    parents: dict[str, dict[int, int]] = {}
    seen: set[str] = set(str(p) for p in before)
    procs_file = os.path.join(cgroup_root(), top, "cgroup.procs")
    end = time.time() + min(seconds, 1.0)
    while True:
        for pid in read(procs_file).split():
            if pid in seen:
                continue
            seen.add(pid)
            cl = cmdline(int(pid))
            if cl == "?":
                continue
            counts[cl] = counts.get(cl, 0) + 1
            stat = read(os.path.join(proc_root(), pid, "stat"))
            if ")" in stat:
                ppid = int(stat[stat.rfind(")") + 2:].split()[1])
                parents.setdefault(cl, {})[ppid] = parents.get(cl, {}).get(ppid, 0) + 1
        if time.time() >= end:
            break
    line = f" — the most CPU is in {top.rsplit('/', 1)[-1]} ({pct:.0f}% of a core)"
    parent = None
    if counts:
        cl = max(counts, key=counts.get)
        line += f", which keeps starting: {cl} (x{counts[cl]} seen)"
        live = {pp: n for pp, n in parents.get(cl, {}).items() if pp > 1 and read(os.path.join(proc_root(), str(pp), "stat"))}
        if live:
            parent = max(live, key=live.get)
            line += f", from pid {parent} ({cmdline(parent)})"
    return line + f"; stop it: {stop_for_cgroup(top, parent)}"


def meminfo() -> dict[str, int]:
    out = {}
    for line in read(os.path.join(proc_root(), "meminfo")).splitlines():
        parts = line.replace(":", " ").split()
        if len(parts) >= 2 and parts[1].isdigit():
            out[parts[0]] = int(parts[1]) * 1024
    return out


def human(seconds: float) -> str:
    seconds = int(seconds)
    if seconds >= 3600:
        return f"{seconds // 3600} h {seconds % 3600 // 60} min"
    if seconds >= 60:
        return f"{seconds // 60} min"
    return f"{seconds} s"


def hwmon_root() -> str:
    # a fake /proc (the tests) is a fake box: it has no sensors unless it names them
    return os.environ.get("BOX_HWMON_ROOT") or ("" if "BOX_PROC_ROOT" in os.environ else "/sys/class/hwmon")


def temperatures() -> dict[str, float]:
    """{"cpu": hottest CPU sensor, "gpu": hottest GPU} in °C; a sensor this box has not is absent."""
    out: dict[str, float] = {}
    root = hwmon_root()
    if not root or not os.path.isdir(root):
        return out
    for chip in os.listdir(root):
        name = read(os.path.join(root, chip, "name")).strip()
        kind = "cpu" if name in ("coretemp", "k10temp", "zenpower") else "gpu" if name == "amdgpu" else ""
        if not kind:
            continue
        for leaf in os.listdir(os.path.join(root, chip)):
            if leaf.startswith("temp") and leaf.endswith("_input"):
                value = read(os.path.join(root, chip, leaf)).strip()
                if value.isdigit():
                    out[kind] = max(out.get(kind, 0.0), int(value) / 1000)
    nvidia = os.environ.get("BOX_NVIDIA_SMI") or (
        shutil.which("nvidia-smi") if "BOX_PROC_ROOT" not in os.environ else "")
    if nvidia:
        try:
            done = subprocess.run([nvidia, "--query-gpu=temperature.gpu", "--format=csv,noheader,nounits"],
                                  capture_output=True, text=True, timeout=10)
            for value in done.stdout.split():
                if value.isdigit():
                    out["gpu"] = max(out.get("gpu", 0.0), float(value))
        except (OSError, subprocess.TimeoutExpired):
            pass
    return out


def power_cap() -> str:
    """The CPU package's long-term limit in watts, as the firmware holds it; "" where it cannot be read."""
    root = os.environ.get("BOX_POWERCAP_ROOT") or "/sys/class/powercap"
    value = read(os.path.join(root, "intel-rapl:0", "constraint_0_power_limit_uw")).strip()
    return f"{int(value) / 1e6:.0f} W" if value.isdigit() else ""


def reading(cfg: dict, state: dict) -> tuple[list[dict], dict]:
    """Every red signal as {key, line}, and the state to keep."""
    red = []
    t = now()
    hz = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100

    # forks: a short sample. /proc/stat's `processes` counts every clone, threads included.
    sample = float(cfg["BOX_SAMPLE_SECONDS"])
    before_n, before, cg_before = forks_total(), procs(), cgroup_usage()
    if sample > 0:
        time.sleep(sample)
    after_n, after, cg_after = forks_total(), procs(), cgroup_usage()
    span = sample
    if sample <= 0:  # no sample (the tests): compare with the last run
        span = t - float(state.get("t", t))
        before_n = int(state.get("forks_total", after_n))
        cg_before = state.get("cgroups", cg_after)
    rate = (after_n - before_n) / span if span > 0 else 0.0
    forks_since = None
    if rate >= float(cfg["BOX_FORKS_PER_SEC"]):
        forks_since = state.get("forks_since", t)
        if t - forks_since >= float(cfg["BOX_FORKS_MINUTES"]) * 60:
            culprit = storm_culprit(cg_before, cg_after, span, before)
            if not (cfg["BOX_BURST_EXEMPT"] and re.search(cfg["BOX_BURST_EXEMPT"], culprit.split("; stop it")[0], re.I)):
                line = f"{rate:.0f} new processes or threads a second (line {cfg['BOX_FORKS_PER_SEC']})"
                red.append({"key": "forks", "line": line + culprit})

    # load and swap
    load = read(os.path.join(proc_root(), "loadavg")).split()
    if load:
        cpus = cpu_count()
        if float(load[0]) >= float(cfg["BOX_LOAD_PER_CPU"]) * cpus:
            sender = load_sender(before, after, span) if span > 0 else ""
            red.append({"key": "load", "line": f"load {load[0]} on {cpus} CPUs (line {float(cfg['BOX_LOAD_PER_CPU']) * cpus:.0f})" + sender})
    mem = meminfo()
    used = mem.get("SwapTotal", 0) - mem.get("SwapFree", 0)
    if used >= float(cfg["BOX_SWAP_GIB"]) * GIB:
        red.append({"key": "swap", "line": f"{used / GIB:.1f} GiB of swap in use (line {cfg['BOX_SWAP_GIB']} GiB)"})

    # hot and orphaned processes, from the ticks since the last run
    last = state.get("procs", {})
    dt = t - float(state.get("t", t))
    keep = {}
    for pid, p in after.items():
        k = f"{pid}:{p['start']}"
        prev = last.get(k, {})
        pct = 100.0 * (p["ticks"] - prev.get("ticks", p["ticks"])) / hz / dt if dt > 0 and prev else 0.0
        hot_since = prev.get("hot_since") if pct >= float(cfg["BOX_HOT_PCT"]) else None
        if pct >= float(cfg["BOX_HOT_PCT"]) and hot_since is None:
            hot_since = float(state.get("t", t))
        keep[k] = {"ticks": p["ticks"], **({"hot_since": hot_since} if hot_since is not None else {})}
        if hot_since is not None and t - hot_since >= float(cfg["BOX_HOT_MINUTES"]) * 60:
            red.append({"key": f"hot:{k}", "line": f"pid {pid} ({cmdline(pid)}) at {pct:.0f}% of a core for "
                        f"{human(t - hot_since)}; stop it: {stop_command(pid)}"})
        orphan = p["tty"] != 0 and p["sid"] > 0 and p["sid"] != pid and p["sid"] not in after
        if orphan and prev and pct >= float(cfg["BOX_ORPHAN_PCT"]):
            red.append({"key": f"orphan:{k}", "line": f"pid {pid} ({cmdline(pid)}) burns {pct:.0f}% of a core and "
                        f"its terminal is gone (session {p['sid']} ended); stop it: {stop_command(pid)}"})

    # disk
    disks = {}
    for path in cfg["BOX_DISK_PATHS"].split():
        try:
            free = shutil.disk_usage(os.path.expanduser(path)).free
        except OSError:
            continue
        if free < float(cfg["BOX_DISK_PAGE_GIB"]) * GIB:
            red.append({"key": f"disk_low:{path}", "plain": True, "line":
                        f"{path} has {free / GIB:.1f} GiB free (line {cfg['BOX_DISK_PAGE_GIB']} GiB)"})
        elif free < float(cfg["BOX_DISK_FREE_GIB"]) * GIB:
            red.append({"key": f"disk:{path}", "line": f"{path} has {free / GIB:.1f} GiB free (line {cfg['BOX_DISK_FREE_GIB']} GiB)"})
        # projected full: the fall over the last half hour, carried forward
        hist = [s for s in state.get("disks", {}).get(path, []) if t - s[0] <= 1800] + [[t, free]]
        disks[path] = hist
        span_s, fallen = t - hist[0][0], hist[0][1] - free
        if span_s >= 600 and fallen > GIB and free * span_s / fallen < float(cfg["BOX_DISK_FULL_HOURS"]) * 3600:
            red.append({"key": f"disk-full-soon:{path}", "line": f"{path} will be full in {human(free * span_s / fallen)}: "
                        f"{free / GIB:.1f} GiB free, {fallen / GIB:.1f} GiB gone in {human(span_s)}"})

    # heat: sustained, with the cap that was supposed to hold it
    hot_since_c = {}
    for kind, degrees in temperatures().items():
        if degrees < float(cfg["BOX_TEMP_C"]):
            continue
        hot_since_c[kind] = state.get("heat_since", {}).get(kind, t)
        if t - hot_since_c[kind] >= float(cfg["BOX_HEAT_MINUTES"]) * 60:
            cap = power_cap()
            red.append({"key": f"heat:{kind}", "line": f"{kind.upper()} at {degrees:.0f} °C for "
                        f"{human(t - hot_since_c[kind])} (line {cfg['BOX_TEMP_C']} °C); "
                        f"{'the CPU is capped at ' + cap if cap else 'no power cap could be read'}"})

    new_state = {"t": t, "forks_total": after_n, "cgroups": cg_after, "procs": keep, "disks": disks,
                 "heat_since": hot_since_c, **({"forks_since": forks_since} if forks_since is not None else {}),
                 "red": sorted(r["key"] for r in red)}
    return red, new_state


def state_path() -> str:
    return os.environ.get("BOX_STATE") or os.path.join(home(), "state", "box-watch.json")


def severity(signal: dict) -> str:
    """An idle-burn under a few percent of a core is worth a record, not a page (BOX_IDLE_HIGH_PCT, 5)."""
    pct = signal.get("pct")
    if signal.get("signal") == "idle-burn" and pct is not None \
            and pct < float(os.environ.get("BOX_IDLE_HIGH_PCT") or settings().get("BOX_IDLE_HIGH_PCT") or 5):
        return "MEDIUM"
    return "HIGH"


def notify(signal: dict, dry: bool) -> None:
    host = os.uname().nodename
    message = f"box-watch {host}: {signal['line']}"
    # `plain` keys are shared with the other wards (housewatch), so one disk is said once
    key = signal["key"] if signal.get("plain") else f"box-watch:{host}:{signal['key']}"
    if dry:
        print(f"would send: {severity(signal)} {message}" if severity(signal) != "HIGH" else f"would send: {message}")
        return
    cmd = os.environ.get("BOX_NOTIFY")
    argv = ([cmd] if cmd else ["bash", os.path.join(ROOT, "bin", "notify", "send.sh"), "--source", "ward",
                               "--severity", severity(signal)]) + ["--key", key, "--message", message]
    subprocess.run(argv, check=False, timeout=60, stdout=subprocess.DEVNULL)


def main(argv: list[str]) -> int:
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0
    mode = argv[0] if argv and not argv[0].startswith("-") else "check"
    if mode not in ("check", "read", "ledger", "budgets", "letter"):
        print("usage: box-watch.py [check [--dry-run] | read [--json] | ledger [<name>] | budgets | letter]", file=sys.stderr)
        return 2
    if mode == "budgets":
        print(box_ledger.budget_report())
        return 0
    if mode == "letter":
        print(box_ledger.letter(home(), now()))
        return 0
    cfg = settings()
    if mode == "ledger":
        if any(a in ("-h", "--help") for a in argv[1:]):
            print(box_ledger.usage())
            return 0
        print(box_ledger.report(home(), argv[1] if len(argv) > 1 else ""))
        return 0
    path = state_path()
    try:
        state = json.loads(read(path) or "{}")
    except ValueError:
        state = {}
    red, new_state = reading(cfg, state)
    # the memory ledger: it samples when its interval is due and otherwise answers what it last found, so a red
    # signal stays red between samples (and is said once). A fault in it never silences the rest of the watch.
    off: list[dict] = []
    try:
        lred, off = box_ledger.tick(cfg, home(), now(), os.uname().nodename, write=(mode == "check"))
        red += lred
        new_state["red"] = sorted(set(new_state["red"]) | {r["key"] for r in lred})
    except Exception as err:  # noqa: BLE001 — named on stderr, the watch goes on
        print(f"box-watch: the memory ledger faulted: {err.__class__.__name__}: {err}", file=sys.stderr)
    if mode == "read":
        if "--json" in argv:
            print(json.dumps({"red": red, "off": off}, indent=1))
        else:
            for r in red:
                print(f"red   {r['line']}")
            for r in off:
                print(f"off   {r['line']}")
            print("ok    nothing red" if not red else f"{len(red)} red")
        return 1 if red else 0
    was = set(state.get("red", []))
    for r in red:
        if r["key"] not in was:
            notify(r, "--dry-run" in argv)
        print(f"red   {r['line']}")
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as handle:
            json.dump(new_state, handle)
        os.replace(tmp, path)
    except OSError as err:
        print(f"box-watch: could not keep the state at {path}: {err}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
