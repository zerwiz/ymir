#!/usr/bin/env python3
"""box_ledger.py — the memory ledger and its four signals, read by box-watch (plan 409 §4.1–4.2, 2026-12-11).

Not a daemon and not a door: `bin/ward/box-watch.py` calls `tick()` on every run, and the ledger samples only when
BOX_LEDGER_MINUTES have passed since its last sample (default 5).

One sample:
  · every HOUSE PROGRAM, matched by its command line against config/house-programs.txt (and the home's own
    <home>/config/house-programs.txt, read first), so it is found in whatever cgroup started it (herdr's, a
    terminal's, another tool's): resident memory and swap (/proc/<pid>/status), CPU time (/proc/<pid>/stat);
  · every UNIT (a `*.service` cgroup) and CONTAINER (a docker-/libpod- scope): memory.current, memory.swap.current,
    memory.peak, the anonymous memory (memory.stat `anon`) and cpu.stat usage_usec.
One JSON line per program, unit and container, appended to <home>/state/ward/mem-ledger.jsonl (a data log,
append-only, RULES/06). On the first sample of a new ISO week the last week's file is compressed beside it
(mem-ledger-<year>-W<week>.jsonl.gz) and a new one is begun.

The signals read a short history kept in <home>/state/ward/mem-ledger-state.json, never the ledger itself (a file
that only grows is not re-read every five minutes). A program's history restarts when its instances change: on a
restart (the oldest process's start time changes) and on a process joining or leaving (the count changes). A program
that gains one instance per session therefore never reads as a leak — the sum grew, but no instance did.

  leak       memory plus swap rose by BOX_LEAK_MB over BOX_LEAK_HOURS, up at each of BOX_LEAK_CHECKS checks across the
             window, and never fell back
  budget     over its declared memory budget (`budget:` in config/units.yaml or an app's app.yaml) for
             BOX_BUDGET_MINUTES
  idle-burn  averaged BOX_IDLE_CPU_PCT of a core or more over BOX_IDLE_HOURS (or the budget's idle_cpu_pct). The
             watch cannot see whether anyone asked the service anything, so the line says "if nobody used it";
             BOX_IDLE_EXEMPT names what works by design
  swap-held  more in swap than in memory, and at least BOX_SWAP_HELD_MB, for BOX_SWAP_HELD_MINUTES

For a unit the memory a signal reads is anonymous memory plus swap: memory.current also counts the page cache,
which the kernel takes back on its own and which is no leak. Agent sessions (kind `agent`) are in the ledger, but
only swap-held is judged for them: their size is a matter for the machine's lanes (plan 409 §4.4).

A unit's history restarts on its oldest process's start time alone: a unit that gains a worker process is still
the same unit, whose memory is the whole cgroup's. A program's history restarts on both, because its row is a SUM
of its processes and a sum that grows only because one more process joined is no leak.

The operator's switch is the truth (plan 404): a name in BOX_OFF, or a service the desk switched off (read by
desk_switch.py, with its units and containers), is shown as `off` and never rings. One that is off yet still running is said once, as its own finding.
A red signal rings once: box-watch's own state keeps what was already said.
"""
# card:
#   id: box-ledger
#   does: sample memory, swap and CPU of every house program, unit and container into the memory ledger, and judge leak, budget, idle-burn and swap-held
#   when: a service grows or burns without reason; read the ledger's trend for one program
#   run: bin/ward/box-watch.py ledger [<name>]
#   effect: read, write
#   test: bin/ward/tests/test_box_ledger.sh
#   reason: box-watch reads the machine's pressure each minute but kept no memory per program and no growth over time (plan 409 §2); this is its ledger, not a new daemon. soak-sampler.sh (plan 286) finds services by unit only and is seated nowhere; this one matches house programs by command line in any cgroup
# end card
from __future__ import annotations

import datetime
import glob
import gzip
import json
import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MB = 1024 * 1024
sys.path.insert(0, HERE)
import desk_switch  # noqa: E402 — the desk's switch, read one way by every ward (plan 404)

DEFAULTS = {
    "BOX_LEDGER": "on", "BOX_LEDGER_MINUTES": "5",
    "BOX_LEAK_MB": "50", "BOX_LEAK_HOURS": "6", "BOX_LEAK_CHECKS": "3",
    "BOX_BUDGET_MINUTES": "15",
    "BOX_IDLE_CPU_PCT": "2", "BOX_IDLE_HOURS": "1", "BOX_IDLE_EXEMPT": "gnome-shell waybar ymir-syn-watch.service", "BOX_IDLE_HIGH_PCT": "5",
    "BOX_SWAP_HELD_MB": "200", "BOX_SWAP_HELD_MINUTES": "60",
    "BOX_OFF": "",
}
# a unit a ledger row must never be: the session itself, not a service in it
SESSION = ("user@", "session-", "init.scope", "wayland-wm@", "graphical-session")
CONTAINER = re.compile(r"^(?:docker|libpod|crio|containerd)-([0-9a-f]{12})[0-9a-f]*\.scope$")


# ── where things are ────────────────────────────────────────────────────────────────────────────
def proc_root() -> str:
    return os.environ.get("BOX_PROC_ROOT", "/proc")


def cgroup_root() -> str:
    return os.environ.get("BOX_CGROUP_ROOT", "/sys/fs/cgroup")


def ledger_dir(home: str) -> str:
    return os.environ.get("BOX_LEDGER_DIR") or os.path.join(home, "state", "ward")


def read(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            return handle.read()
    except OSError:
        return ""


def number(path: str) -> int | None:
    text = read(path).strip()
    return int(text) if text.isdigit() else None


# ── the house's programs ────────────────────────────────────────────────────────────────────────
def program_rules(home: str) -> list[tuple[str, str, re.Pattern]]:
    """(name, kind, pattern) from the home's list, then the repository's; the first rule that matches wins.

    A line is `<name> <kind> <regex>`; a name of `@1` takes the pattern's first group as the name."""
    rules = []
    for path in (os.path.join(home, "config", "house-programs.txt") if home else "",
                 os.environ.get("BOX_PROGRAMS_FILE") or os.path.join(ROOT, "config", "house-programs.txt")):
        for line in read(path).splitlines() if path else []:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split(None, 2)
            if len(parts) < 3:
                continue
            try:
                rules.append((parts[0], parts[1], re.compile(parts[2])))
            except re.error:
                continue
    return rules


def classify(cmd: str, rules) -> tuple[str, str] | None:
    for name, kind, pat in rules:
        m = pat.search(cmd)
        if m:
            return (m.group(1) if name == "@1" and m.groups() else name), kind
    return None


def proc_rows(rules) -> list[dict]:
    """One row per house program: its processes summed."""
    hz = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
    root = proc_root()
    found: dict[str, dict] = {}
    try:
        names = os.listdir(root)
    except OSError:
        return []
    for pid in names:
        if not pid.isdigit():
            continue
        cmd = read(os.path.join(root, pid, "cmdline")).replace("\0", " ").strip()
        if not cmd:
            continue
        hit = classify(cmd, rules)
        if not hit:
            continue
        stat = read(os.path.join(root, pid, "stat"))
        if ")" not in stat:
            continue
        f = stat[stat.rfind(")") + 2:].split()
        status = read(os.path.join(root, pid, "status"))
        kb = {k: 0 for k in ("VmRSS", "VmSwap")}
        for line in status.splitlines():
            key = line.split(":", 1)[0]
            if key in kb:
                try:
                    kb[key] = int(line.split()[1])
                except (IndexError, ValueError):
                    pass
        unit = ""
        for line in read(os.path.join(root, pid, "cgroup")).splitlines():
            if line.startswith("0::"):
                leaf = line[3:].rstrip("/").rsplit("/", 1)[-1]
                unit = leaf if leaf.endswith(".service") else ""
        try:
            ticks, start = int(f[11]) + int(f[12]), int(f[19])
        except (IndexError, ValueError):
            continue
        name, kind = hit
        row = found.setdefault(name, {"kind": kind, "name": name, "mem_mb": 0.0, "swap_mb": 0.0, "cpu_s": 0.0,
                                      "n": 0, "gen": start, "units": set()})
        row["mem_mb"] += kb["VmRSS"] / 1024
        row["swap_mb"] += kb["VmSwap"] / 1024
        row["cpu_s"] += ticks / hz
        row["n"] += 1
        row["gen"] = min(row["gen"], start)
        if unit:
            row["units"].add(unit)
    for row in found.values():
        # the generation is the oldest instance's start time AND how many instances there are, so a program that
        # gains or loses one (a session opening, a worker exiting) starts a new history rather than reading as a leak
        row["gen"] = f"{int(row['gen'])}:{row['n']}"
    return list(found.values())


def unit_rows() -> list[dict]:
    """One row per service and container cgroup."""
    out = []
    root = cgroup_root()
    for here, _dirs, files in os.walk(root):
        leaf = os.path.basename(here)
        box = CONTAINER.match(leaf)
        if not (box or leaf.endswith(".service")) or leaf.startswith(SESSION) or "memory.current" not in files:
            continue
        cur = number(os.path.join(here, "memory.current"))
        if not cur:
            continue
        anon = None
        for line in read(os.path.join(here, "memory.stat")).splitlines():
            if line.startswith("anon "):
                anon = int(line.split()[1])
                break
        usec = 0
        for line in read(os.path.join(here, "cpu.stat")).splitlines():
            if line.startswith("usage_usec "):
                usec = int(line.split()[1])
        procs = read(os.path.join(here, "cgroup.procs")).split()
        gen = 0
        if procs:  # the cgroup's oldest process: a restart changes it, a worker coming and going does not
            starts = []
            for pid in procs[:64]:
                stat = read(os.path.join(proc_root(), pid, "stat"))
                if ")" in stat:
                    try:
                        starts.append(int(stat[stat.rfind(")") + 2:].split()[19]))
                    except (IndexError, ValueError):
                        pass
            gen = min(starts) if starts else 0
        rel = os.path.relpath(here, root)
        out.append({
            "kind": "container" if box else "unit",
            "name": (f"container {box.group(1)}" if box else leaf),
            "scope": "user" if "/user@" in "/" + rel else "system",
            "mem_mb": cur / MB, "anon_mb": (anon / MB) if anon is not None else None,
            "swap_mb": (number(os.path.join(here, "memory.swap.current")) or 0) / MB,
            "peak_mb": (lambda p: p / MB if p is not None else None)(number(os.path.join(here, "memory.peak"))),
            "cpu_s": usec / 1e6, "gen": gen, "clients": serving(procs),
        })
    return out


def serving(pids: list[str]) -> bool:
    """True when somebody is connected: an established TCP connection on a port one of these processes listens on."""
    inodes = set()
    for pid in pids[:64]:
        fd = os.path.join(proc_root(), pid, "fd")
        try:
            for name in os.listdir(fd):
                try:
                    link = os.readlink(os.path.join(fd, name))
                except OSError:
                    continue
                if link.startswith("socket:["):
                    inodes.add(link[8:-1])
        except OSError:
            continue
    listening, open_ports = set(), set()
    for table in ("tcp", "tcp6"):
        for line in read(os.path.join(proc_root(), "net", table)).splitlines()[1:]:
            f = line.split()
            if len(f) > 9 and f[9] in inodes:
                port = f[1].rsplit(":", 1)[-1]
                (listening if f[3] == "0A" else open_ports if f[3] == "01" else set()).add(port)
    return bool(listening & open_ports)


# ── budgets (plan 409 §4.3) ─────────────────────────────────────────────────────────────────────
# One line where the unit or the app is declared: `budget: { memory_mb: 150, idle_cpu_pct: 2 }`. A unit or app with no
# line is reported as "no budget", never guessed; a line that is not two positive numbers is "invalid" and not applied.
def check_budget(budget) -> str:
    """'' when the line is good, else what is wrong with it."""
    if not isinstance(budget, dict) or not budget:
        return "a budget is a mapping: { memory_mb: <MB>, idle_cpu_pct: <percent of a core> }"
    for k, v in budget.items():
        if k not in ("memory_mb", "idle_cpu_pct"):
            return f"unknown key {k} (memory_mb, idle_cpu_pct)"
        if isinstance(v, bool) or not isinstance(v, (int, float)) or v <= 0:
            return f"{k} must be a positive number, not {v!r}"
        if k == "idle_cpu_pct" and v > 100 * (os.cpu_count() or 1):
            return f"idle_cpu_pct {v} is more than every core of this machine"
    return ""


def _yaml():
    import yaml
    return yaml, getattr(yaml, "CSafeLoader", yaml.SafeLoader)


def budget_rows() -> list[dict]:
    """Every unit in config/units.yaml and every app (installed, or in this tree), with its budget or none.

    {who, kind: unit|app, source, units: [unit names it covers], budget: dict|None, fault: str}"""
    rows: list[dict] = []
    try:
        yaml, loader = _yaml()
    except ImportError:
        return rows

    def load(path):
        try:
            return yaml.load(read(path), Loader=loader) or {}  # noqa: S506 — a safe loader
        except yaml.YAMLError as exc:
            return {"__fault__": f"{path} is not YAML ({exc.__class__.__name__})"}

    units = os.environ.get("BOX_UNITS_YAML") or os.path.join(ROOT, "config", "units.yaml")
    doc = load(units)
    for entry in doc.get("units") or []:
        if not isinstance(entry, dict) or not entry.get("name"):
            continue
        b = entry.get("budget")
        rows.append({"who": entry["name"], "kind": "unit", "source": "config/units.yaml",
                     "units": [f"{entry['name']}.service"], "budget": b if b is not None else None,
                     "fault": check_budget(b) if b is not None else ""})
    apps_home = os.environ.get("YMIR_APPS_HOME") or os.path.join(
        os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "ymir-apps")
    seen = set()
    for path in sorted(glob.glob(os.path.join(apps_home, "*", "current", "app.yaml"))
                       + glob.glob(os.path.join(ROOT, "apps", "*", "app.yaml"))):
        app = load(path)
        if not isinstance(app, dict):
            continue
        name = str(app.get("name") or os.path.basename(os.path.dirname(os.path.dirname(path))))
        if name in seen:
            continue
        seen.add(name)
        b = app.get("budget")
        rows.append({"who": name, "kind": "app", "source": path.replace(os.path.expanduser("~"), "~"),
                     "units": [str(u) if str(u).endswith(".service") else f"{u}.service" for u in app.get("units") or []],
                     "budget": b, "fault": app.get("__fault__") or (check_budget(b) if b is not None else "")})
    return rows


def declared_budgets() -> dict[str, dict]:
    """{name: {memory_mb, idle_cpu_pct}}: every good budget line, keyed by each unit it covers (and an app's own name).
    An invalid line is not applied."""
    out: dict[str, dict] = {}
    for row in budget_rows():
        if row["budget"] is None or row["fault"]:
            continue
        clean = {k: float(v) for k, v in row["budget"].items()}
        for n in row["units"] + ([row["who"]] if row["kind"] == "app" else []):
            out[n] = clean
    return out


def budget_report() -> str:
    rows = budget_rows()
    out = [f"budgets[{len(rows)}]{{who,kind,memory_mb,idle_cpu_pct,state,source}}:"]
    for r in rows:
        b = r["budget"] or {}
        state = f"invalid: {r['fault']}" if r["fault"] else ("budget" if r["budget"] is not None else "no budget")
        out.append(f'  "{r["who"]}","{r["kind"]}","{b.get("memory_mb", "-")}","{b.get("idle_cpu_pct", "-")}",'
                   f'"{state}","{r["source"]}"')
    have = sum(1 for r in rows if r["budget"] is not None and not r["fault"])
    out.append(f"{have} of {len(rows)} declare a budget; the rest are reported as no budget, never guessed "
               "(plan 409 §4.3: the round in §5 sets them at the measured idle value plus headroom)")
    return "\n".join(out)


# ── the operator's switch (plan 404) ────────────────────────────────────────────────────────────
def switched_off(cfg: dict, home: str, state_dir: str) -> set[str]:
    off = set(cfg.get("BOX_OFF", "").split()) | desk_switch.switched_off(home, state_dir)[0]
    return off | {n + ".service" for n in off if not n.endswith(".service")}


# ── the four signals ────────────────────────────────────────────────────────────────────────────
def weight(row: dict) -> float:
    """Memory plus swap: anonymous memory for a cgroup (its page cache is no leak), resident memory for a program."""
    mem = row.get("anon_mb") if row.get("anon_mb") is not None else row["mem_mb"]
    return float(mem) + float(row.get("swap_mb") or 0)


def human_h(seconds: float) -> str:
    h, m = int(seconds // 3600), int(seconds % 3600 // 60)
    return f"{h} h {m} min" if h else f"{m} min"


def next_cmd(row: dict) -> str:
    if row["kind"] == "unit":
        return f"{'systemctl --user' if row.get('scope') == 'user' else 'systemctl'} status {row['name']}"
    return f"bin/ward/box-watch.py ledger '{row['name']}'"


def at(hist: list, when: float) -> list:
    return min(hist, key=lambda s: abs(s[0] - when))


def judge(rows: list[dict], hist: dict, marks: dict, cfg: dict, budgets: dict, t: float) -> list[dict]:
    red = []
    interval = float(cfg["BOX_LEDGER_MINUTES"]) * 60
    exempt = set(cfg["BOX_IDLE_EXEMPT"].split())
    for row in rows:
        key = f"{row['kind']}:{row['name']}"
        h = hist.get(key, [])
        kind, name, w = row["kind"], row["name"], weight(row)
        agent = kind == "agent"
        # leak
        win = float(cfg["BOX_LEAK_HOURS"]) * 3600
        checks = max(1, int(cfg["BOX_LEAK_CHECKS"]))
        if not agent and h and h[0][0] <= t - win + interval / 2:
            pts = [at(h, t - win + win * k / checks)[1] for k in range(checks + 1)]
            # never falls back: no sample in the window drops more than a fifth of the line below the highest before it
            # (a program that gave memory back is breathing, not leaking)
            inside = [s[1] for s in h if s[0] >= t - win - interval / 2]
            tol, top, fell = float(cfg["BOX_LEAK_MB"]) / 5, float("-inf"), False
            for v in inside:
                fell = fell or v < top - tol
                top = max(top, v)
            if (not fell and all(b > a for a, b in zip(pts, pts[1:]))
                    and pts[-1] - pts[0] >= float(cfg["BOX_LEAK_MB"])):
                red.append({"key": f"leak:{key}", "signal": "leak", "row": row, "line":
                            f"leak: {name} ({kind}) grew {' → '.join(f'{p:.0f}' for p in pts)} MB of memory plus swap "
                            f"over {human_h(win)}, not restarted, never falling back; next: {next_cmd(row)}"})
        # budget
        b = budgets.get(name) or budgets.get(name.removesuffix(".service"))
        limit = (b or {}).get("memory_mb")
        if limit and not agent and w > limit:
            since = marks.setdefault("over", {}).setdefault(key, t)
            if t - since >= float(cfg["BOX_BUDGET_MINUTES"]) * 60 - 1:
                red.append({"key": f"budget:{key}", "signal": "budget", "row": row, "line":
                            f"budget: {name} ({kind}) holds {w:.0f} MB against its budget of {limit:.0f} MB, for "
                            f"{human_h(t - since)}; next: {next_cmd(row)}"})
        else:
            marks.setdefault("over", {}).pop(key, None)
        # idle-burn
        iwin = float(cfg["BOX_IDLE_HOURS"]) * 3600
        line_pct = float((b or {}).get("idle_cpu_pct") or cfg["BOX_IDLE_CPU_PCT"])
        # somebody connected to it inside the window means it was used, not idle (plan 430)
        if row.get("clients"):
            marks.setdefault("used", {})[key] = t
        unused = t - marks.get("used", {}).get(key, float("-inf")) >= iwin
        if not agent and unused and name not in exempt and h and h[0][0] <= t - iwin + interval / 2:
            first = at(h, t - iwin)
            span = h[-1][0] - first[0]
            pct = 100.0 * (h[-1][2] - first[2]) / span if span > 0 else 0.0
            if pct >= line_pct:
                red.append({"key": f"idle-burn:{key}", "signal": "idle-burn", "row": row, "pct": pct, "line":
                            f"idle-burn: {name} ({kind}) averaged {pct:.1f}% of a core over {human_h(span)} (line "
                            f"{line_pct:g}%); if nobody used it then, it burns idle; next: {next_cmd(row)}"})
        # swap-held
        swap, mem = float(row.get("swap_mb") or 0), float(row["mem_mb"])
        if swap >= float(cfg["BOX_SWAP_HELD_MB"]) and swap > mem:
            since = marks.setdefault("swap", {}).setdefault(key, t)
            if t - since >= float(cfg["BOX_SWAP_HELD_MINUTES"]) * 60 - 1:
                red.append({"key": f"swap-held:{key}", "signal": "swap-held", "row": row, "line":
                            f"swap-held: {name} ({kind}) holds {swap:.0f} MB in swap against {mem:.0f} MB in memory, "
                            f"for {human_h(t - since)}; next: {next_cmd(row)}"})
        else:
            marks.setdefault("swap", {}).pop(key, None)
    # a program inside a unit that is red for the same signal is the same finding: said once, by the unit
    unit_red = {(r["signal"], r["row"]["name"]) for r in red if r["row"]["kind"] == "unit"}
    return [r for r in red if not (r["row"]["kind"] in ("program", "agent")
                                   and any((r["signal"], u) in unit_red for u in r["row"].get("units", ())))]


# ── one run ─────────────────────────────────────────────────────────────────────────────────────
def iso_week(t: float) -> str:
    y, w, _ = datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isocalendar()
    return f"{y}-W{w:02d}"


def rotate(path: str, week: str) -> None:
    """Compress last week's ledger beside it; the new week starts a new file."""
    if not os.path.isfile(path) or not week:
        return
    dest = os.path.join(os.path.dirname(path), f"mem-ledger-{week}.jsonl.gz")
    n = 2
    while os.path.exists(dest):
        dest = os.path.join(os.path.dirname(path), f"mem-ledger-{week}-{n}.jsonl.gz")
        n += 1
    with open(path, "rb") as src, gzip.open(dest, "wb") as out:
        shutil.copyfileobj(src, out)
    os.remove(path)


def load_state(path: str) -> dict:
    try:
        return json.loads(read(path) or "{}")
    except ValueError:
        return {}


def tick(cfg: dict, home: str, t: float, host: str, write: bool = True) -> tuple[list[dict], list[dict]]:
    """(red, off): the ledger's signals now. Samples, appends and judges when a sample is due; between samples it
    answers what the last sample found, so a red signal stays red (and box-watch says it once)."""
    if str(cfg.get("BOX_LEDGER", "on")).lower() in ("off", "0", "no"):
        return [], []
    d = ledger_dir(home)
    spath = os.path.join(d, "mem-ledger-state.json")
    state = load_state(spath)
    due = t - float(state.get("t", 0)) >= float(cfg["BOX_LEDGER_MINUTES"]) * 60 - 1
    if write and due:
        rows = proc_rows(program_rules(home)) + unit_rows()
        hist, marks = state.get("hist", {}), state.get("marks", {})
        keep_s = max(float(cfg["BOX_LEAK_HOURS"]), float(cfg["BOX_IDLE_HOURS"])) * 3600 \
            + 2 * float(cfg["BOX_LEDGER_MINUTES"]) * 60
        live = set()
        for row in rows:
            key = f"{row['kind']}:{row['name']}"
            live.add(key)
            h = [s for s in hist.get(key, []) if s[0] >= t - keep_s and s[3] == row["gen"]]
            h.append([t, round(weight(row), 1), round(row["cpu_s"], 2), row["gen"]])
            hist[key] = h
        hist = {k: v for k, v in hist.items() if k in live}
        for m in marks.values():
            for k in [k for k in m if k not in live]:
                m.pop(k)
        red = judge(rows, hist, marks, cfg, declared_budgets(), t)
        off = switched_off(cfg, home, os.path.join(home, "state") if home else d)
        said, quiet = [], []
        for r in red:
            (quiet if r["row"]["name"] in off else said).append(r)
        for row in rows:  # plan 404 §2.3: off, yet running — its own finding, said once
            if row["kind"] == "unit" and row["name"] in off:
                said.append({"key": f"running-off:{row['name']}", "signal": "running-off", "row": row, "line":
                             f"{row['name']} was switched off, yet it is running ({row['mem_mb']:.0f} MB): something "
                             f"starts it again; next: {next_cmd(row)}"})
        stamp = datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        os.makedirs(d, exist_ok=True)
        lpath = os.path.join(d, "mem-ledger.jsonl")
        week = iso_week(t)
        if state.get("week") and state["week"] != week:
            rotate(lpath, state["week"])
        with open(lpath, "a", encoding="utf-8") as fh:
            for row in rows:
                line = {"t": stamp, "host": host, **{k: (round(v, 1) if isinstance(v, float) else v)
                                                     for k, v in row.items() if k != "units" and v is not None}}
                fh.write(json.dumps(line, ensure_ascii=False) + "\n")
        state = {"t": t, "week": week, "hist": hist, "marks": marks,
                 "red": [{"key": r["key"], "line": r["line"]} for r in said],
                 "off": [{"key": r["key"], "line": r["line"]} for r in quiet]}
        tmp = spath + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(state, fh)
        os.replace(tmp, spath)
    return list(state.get("red", [])), list(state.get("off", []))


def report(home: str, name: str = "") -> str:
    """The ledger's own view, from its kept history: top by memory and by CPU, with the trend over the window."""
    state = load_state(os.path.join(ledger_dir(home), "mem-ledger-state.json"))
    hist = state.get("hist", {})
    if not hist:
        return "the ledger has no sample yet (box-watch samples every BOX_LEDGER_MINUTES)"
    rows = []
    for key, h in hist.items():
        if name and key.split(":", 1)[1] != name:
            continue
        span = h[-1][0] - h[0][0]
        cpu = 100.0 * (h[-1][2] - h[0][2]) / span if span > 0 else 0.0
        rows.append((key, h[0][1], h[-1][1], cpu, span))
    rows.sort(key=lambda r: -r[2])
    out = [f"ledger[{len(rows)}]{{who,mb_now,mb_first,cpu_pct,over}}:"]
    for key, first, last, cpu, span in rows[: 40 if not name else None]:
        out.append(f'  "{key}","{last:.0f}","{first:.0f}","{cpu:.1f}","{human_h(span)}"')
    for r in state.get("red", []):
        out.append(f"red   {r['line']}")
    for r in state.get("off", []):
        out.append(f"off   {r['line']}")
    return "\n".join(out)


# ── the weekly letter (plan 409 §4.5) ───────────────────────────────────────────────────────────
def samples(home: str, since: float):
    """Every ledger line no older than `since`: the live file and the weeks compressed beside it, streamed."""
    d = ledger_dir(home)
    paths = sorted(glob.glob(os.path.join(d, "mem-ledger-*.jsonl.gz"))) + [os.path.join(d, "mem-ledger.jsonl")]
    for path in paths:
        try:
            with (gzip.open if path.endswith(".gz") else open)(path, "rt", encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    try:
                        row = json.loads(line)
                        when = datetime.datetime.strptime(row["t"], "%Y-%m-%dT%H:%M:%SZ")
                        at_s = when.replace(tzinfo=datetime.timezone.utc).timestamp()
                        if at_s >= since:
                            yield at_s, row
                    except (ValueError, KeyError, TypeError):
                        continue
        except (OSError, EOFError):
            continue


def letter(home: str, t: float, days: float = 7) -> str:
    """The week in short prose: the top ten by memory and by CPU, what grew, and what is over its budget."""
    who: dict[str, dict] = {}
    for at_s, row in sorted(samples(home, t - days * 86400), key=lambda s: s[0]):
        name = row.get("name")
        if not name:
            continue
        now_mb = weight(row)
        seen = who.setdefault(f"{row.get('kind')}:{name}", {"name": name, "first": now_mb, "peak": 0.0, "cpu": 0.0})
        # CPU time is a counter from the program's start: a restart begins it again, so only a rise is counted
        if "cpu_s" in row and seen.get("gen") == row.get("gen"):
            seen["cpu"] += max(0.0, row["cpu_s"] - seen["cpu_s"])
        seen.update(last=now_mb, peak=max(seen["peak"], now_mb), gen=row.get("gen"), cpu_s=row.get("cpu_s", 0.0))
    if not who:
        return f"The memory ledger holds no sample from the last {days:g} days on this seat."
    rows = list(who.values())
    out = [f"The last {days:g} days on this seat."]
    top = sorted(rows, key=lambda r: -r["peak"])[:10]
    out.append("Most memory: " + "; ".join(f"{r['name']}: {r['peak']:.0f} MB at its highest" for r in top) + ".")
    busy = [r for r in sorted(rows, key=lambda r: -r["cpu"])[:10] if r["cpu"] >= 1]
    out.append("Most CPU: " + ("; ".join(f"{r['name']}: {r['cpu']:.0f} CPU seconds" for r in busy)
                               if busy else "nothing used a full second") + ".")
    grown = sorted((r for r in rows if r["last"] - r["first"] >= 50), key=lambda r: r["first"] - r["last"])[:10]
    out.append("What grew: " + ("; ".join(f"{r['name']}, from {r['first']:.0f} to {r['last']:.0f} MB"
                                           for r in grown) if grown else "nothing by 50 MB or more") + ".")
    budgets = declared_budgets()
    over = [f"{r['name']} holds {r['last']:.0f} MB against a budget of {budgets[r['name']]['memory_mb']:.0f} MB"
            for r in rows if r["name"] in budgets and r["last"] > budgets[r["name"]].get("memory_mb", float("inf"))]
    out.append("Over budget: " + ("; ".join(over) if over else "nothing with a budget is over it") + ".")
    return "\n\n".join(out)


def usage() -> str:
    """The one answer to `--help`: what it is, how it is run, what it judges."""
    return "\n".join([
        __doc__.split("One sample:")[0].strip(),
        "",
        "usage: box_ledger.py [<name>]      the ledger's view (the same as `box-watch.py ledger [<name>]`)",
        "       box_ledger.py --help        this page",
        "       box-watch.py check          ... which samples into the ledger and rings the four signals",
        "",
        "Signals: leak, budget, idle-burn, swap-held (defaults in DEFAULTS above, overridden in box-watch.env).",
        "Ledger: <home>/state/ward/mem-ledger.jsonl · history: <home>/state/ward/mem-ledger-state.json.",
    ])


if __name__ == "__main__":  # the ledger's own view; box-watch.py ledger [<name>] is the same answer
    import sys
    if any(a in ("-h", "--help") for a in sys.argv[1:]):
        print(usage())
        sys.exit(0)
    sys.path.insert(0, os.path.join(HERE, "garmr"))
    try:
        import common
        _home = common.ymir_home()
    except Exception:  # noqa: BLE001
        _home = os.path.expanduser(os.environ.get("YMIR_HOME", ""))
    print(report(_home, sys.argv[1] if len(sys.argv) > 1 else ""))
