#!/usr/bin/env python3
"""room.py — the fleet's room, the governor's verdict and the status board (plan 419 parts 6, 7 and 8).

Called by bin/fleet/room.sh and bin/fleet/governor.sh, which resolve the home and pass it in. Verbs:

  here   [--json]                  this machine's room, measured now, with its budget and verdict
  fleet  [--json] [--fresh]        every fleet machine, measured over its road (cached 60 s), the silent ones named
  check  [--heavy] [--json]        the governor: exit 0 room, 3 hold (with the reasons and a machine that has room),
                                   4 not measured (the caller goes on, warned)
  board  [--json] [--fresh]        the fleet board: every machine's room and every claim with its progress
  place  [--heavy] [--exclude a,b] [--json] [--fresh]
                                   where a held errand goes: every other machine with room, roomiest first (score():
                                   free cores, discounted by low memory and by heat); exit 0 some, 3 none

THE FLEET is every machine in the home's registry (hodd/data/fleet.json) that has a builder budget
(`hosts.<host>.builders`) and a road (`ssh`, or `user` and `tailnet`), and this machine. A machine joins the board
the day its budget is recorded; no machine name is written in this file.

THE VERDICT IS MEASURED HEADROOM. A machine HOLDS new work when any one is true (each limit is the registry's
`hosts.<host>.governor.<name>` (heavy: `<name>_heavy`), else the env YMIR_GOV_<NAME>, else the default below; a
heavy job — a build, a test suite, a model load — needs more headroom than a light worker):

  name              light     heavy            what it reads
  free_cores        1         a quarter (>=2)  cores minus the 5-minute load: fewer free cores than this holds
  temp_c            90        85               the hottest CPU sensor, averaged over the last 60 s
  gpu_temp_c        87        83               the hottest GPU
  mem_avail_pct     10        15               memory available, as a share of all memory
  swap_used_pct     60        60               swap in use, as a share of all swap — holds ONLY with memory pressure:
  swap_mem_avail_pct  15      15               ... memory available under this share,
  swap_mem_avail_gb   4       4                ... or under this many GB,
  swap_io_pages_s     256     256              ... or pages moving to and from swap (pswpin + pswpout, /proc/vmstat)
  gpu_mem_free_pct  -         10               the freest GPU's free memory (a heavy job may load a model)

The number of workers is shown on the board and NEVER holds a machine: workers cost what they measure.

THE CHILL (bin/fleet/chill.py, `governor.sh chill`) acts on running work past heat, load or memory; its lines
are `strain()` below, with a margin to fall back under before anything is resumed.

A limit nobody measured is not judged, and says so; an unmeasured machine is "unknown", never "room".
"""
import calendar
import concurrent.futures
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

# --help is answered before anything runs, by every entry script (bin/gates/help-line.py)
if __name__ == "__main__" and sys.argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

HERE_DIR = Path(__file__).resolve().parent
MEASURE = HERE_DIR / "room_measure.py"
LIMITS = {  # name: (light, heavy); None = not judged for that lane
    "free_cores": (1.0, None),  # heavy: a quarter of the cores, never under 2 (limit())
    "temp_c": (90.0, 85.0),
    "gpu_temp_c": (87.0, 83.0),
    "mem_avail_pct": (10.0, 15.0),
    "swap_used_pct": (60.0, 60.0),
    "swap_mem_avail_pct": (15.0, 15.0),
    "swap_mem_avail_gb": (4.0, 4.0),
    "swap_io_pages_s": (256.0, 256.0),
    "gpu_mem_free_pct": (None, 10.0),
    "chill_load_per_core": (1.25, None),  # past this (1- and 5-minute) the governor pauses running work
}
CACHE_TTL = int(os.environ.get("YMIR_ROOM_CACHE_SECONDS", "60"))
SSH_TIMEOUT = int(os.environ.get("YMIR_ROOM_SSH_TIMEOUT", "15"))


def this_host():
    return os.environ.get("YMIR_ROOM_HOST") or socket.gethostname().split(".")[0].lower()


def registry(home):
    path = os.environ.get("YMIR_FLEET_REGISTRY") or os.path.join(home, "hodd", "data", "fleet.json")
    try:
        return json.load(open(path)).get("hosts") or {}
    except (OSError, ValueError):
        return {}


def budget_of(row):
    v = (row or {}).get("builders")
    if isinstance(v, bool) or not isinstance(v, int) or v < 1:
        return None
    return v


def road_of(row):
    if row.get("ssh"):
        return row["ssh"]
    if row.get("user") and row.get("tailnet"):
        return f"{row['user']}@{row['tailnet']}"
    return None


def fleet_hosts(hosts, me):
    names = [h for h, row in hosts.items() if isinstance(row, dict) and budget_of(row) and road_of(row)]
    if me not in names:
        names.append(me)
    return sorted(names)


# ── measuring ────────────────────────────────────────────────────────────────
# The home's CPU power cap for a machine (config/power-cap.yaml: host → pl1_w, pl2_w), read so a hot machine's verdict
# can say whether its limit is above the value the house chose (bin/fleet/power-cap.sh is the door that sets it).
HOME_FOR_CAP = [None]


def set_home(home):
    HOME_FOR_CAP[0] = home


def home_cap(host):
    """→ {"pl1_w": float|None, "pl2_w": float|None} the home holds for `host`, or None when it holds nothing."""
    home = HOME_FOR_CAP[0]
    if not home or not host:
        return None
    try:
        lines = open(os.path.join(home, "config", "power-cap.yaml")).read().splitlines()
    except OSError:
        return None
    out, inside, indent = {}, False, 0
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        pad = len(line) - len(line.lstrip())
        if re.match(rf"\s*{re.escape(host)}\s*:", line):
            inside, indent = True, pad
            out.update({k: float(v) for k, v in re.findall(r"(pl[12]_w)\s*:\s*([0-9.]+)", line)})
            if "{" in line:
                break
            continue
        if inside:
            if pad <= indent:
                break
            out.update({k: float(v) for k, v in re.findall(r"(pl[12]_w)\s*:\s*([0-9.]+)", line)})
    return out or None


def cap_note(m):
    """What a hot machine's CPU power cap is, in words, for the end of a heat reason: the limits, the live watts, the
    home's value, and whether the limit is above it (the cause of the heat on a laptop part left at its firmware limit).
    Empty when the machine did not report a cap (an older release, a platform without powercap)."""
    cap = (m or {}).get("power_cap")
    if cap is None or "power_cap" not in (m or {}):
        return ""
    live = f", drawing {cap['watts']:.0f} W live" if cap.get("watts") is not None else ""
    if cap.get("pl1_w") is None and cap.get("pl2_w") is None:
        return f" — this machine exposes no CPU power limit to set{live}; the heat is the load"
    have = " / ".join(f"{cap[k]:.0f}" for k in ("pl1_w", "pl2_w") if cap.get(k) is not None)
    text = f" — the CPU is capped at {have} W{live}"
    want = home_cap((m or {}).get("host") or this_host())
    if not want:
        return text + "; the home holds no cap for this machine (set one in config/power-cap.yaml)"
    shown = " / ".join(f"{want[k]:.0f}" for k in ("pl1_w", "pl2_w") if want.get(k) is not None)
    above = [k for k in ("pl1_w", "pl2_w") if want.get(k) is not None and cap.get(k) is not None and cap[k] > want[k] + 0.5]
    if above:
        return text + f"; the home holds {shown} W, so the limit is above it: run bin/fleet/power-cap.sh install"
    return text + f"; that is the home's {shown} W, so the heat is the load"


def measure_here():
    fixture = os.environ.get("YMIR_ROOM_FIXTURE")  # tests: a measurement read from a file, never /proc
    if fixture:
        doc = json.load(open(fixture))
        doc = doc if "cores" in doc else doc.get(this_host())  # a map of machines: this one, or None (unmeasured)
        if doc is not None:
            try:
                doc["chill"] = json.load(open(chill_state_path()))
            except (OSError, ValueError):
                pass
        return doc
    r = subprocess.run([sys.executable, "-I", str(MEASURE)], capture_output=True, text=True, timeout=30)
    return json.loads(r.stdout)


def measure_far(host, road):
    fixture = os.environ.get("YMIR_ROOM_FIXTURE")
    if fixture:
        doc = json.load(open(fixture))
        if host in doc:
            return doc[host], None
        return None, "no answer (not in the fixture)"
    try:
        r = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", road, "python3", "-I", "-"],
            stdin=open(MEASURE), capture_output=True, text=True, timeout=SSH_TIMEOUT)
    except subprocess.TimeoutExpired:
        return None, f"no answer in {SSH_TIMEOUT}s"
    except OSError as e:
        return None, f"ssh could not run ({e})"
    if r.returncode != 0:
        err = (r.stderr.strip().splitlines() or ["exit %d" % r.returncode])[-1][:160]
        return None, f"no answer ({err})"
    try:
        return json.loads(r.stdout), None
    except ValueError:
        return None, "answered, but not with a measurement"


def chill_state_path():
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return os.environ.get("YMIR_CHILL_STATE") or os.path.join(base, "ymir", "governor-chill.json")


# ── judging ──────────────────────────────────────────────────────────────────
def limit(row, name, heavy, cores=0):
    base = LIMITS[name][1 if heavy else 0]
    if name == "free_cores" and heavy:
        base = max(2.0, cores / 4.0)
    gov = (row or {}).get("governor") or {}
    key = name + ("_heavy" if heavy else "")
    if isinstance(gov.get(key), (int, float)):
        return float(gov[key])
    env = os.environ.get("YMIR_GOV_" + key.upper())
    if env:
        try:
            return float(env)
        except ValueError:
            pass
    return base


def workers_of(m):
    """The Cloudroom threads and Ymir workers on a machine: shown on the board, never a reason to hold. A person's
    own session and the helm ("other") are listed and are not workers."""
    k = ((m or {}).get("agents") or {}).get("by_kind")
    if k is None:
        return None
    return k.get("cloudroom", 0) + k.get("ymir", 0)


def free_cores(m):
    cores, load = (m or {}).get("cores"), ((m or {}).get("load") or {}).get("5m")
    return round(cores - load, 1) if cores and load is not None else None


def gpu_reading(m):
    """→ (the hottest GPU °C, the freest GPU's free memory %), each None when nobody measured it."""
    temps, free = [], []
    for g in (m or {}).get("gpus") or []:
        if g.get("temp_c") is not None:
            temps.append(g["temp_c"])
        if g.get("mem_total_mb") and g.get("mem_used_mb") is not None:
            free.append(100.0 * (g["mem_total_mb"] - g["mem_used_mb"]) / g["mem_total_mb"])
    return (max(temps) if temps else None), (max(free) if free else None)


def swap_pressure(m, row, heavy=False):
    """→ (why, judged). Idle pages stay in swap long after their cause is gone, so a full swap alone says nothing:
    it counts with low memory available, or with pages moving. `judged` is False when neither was measured."""
    sw, mem = m.get("swap") or {}, m.get("memory") or {}
    used = sw.get("used_pct")
    if not sw.get("total_mb") or used is None or used < limit(row, "swap_used_pct", heavy):
        return None, True
    pct, mb = mem.get("available_pct"), mem.get("available_mb")
    rates = [sw[k] for k in ("in_pages_s", "out_pages_s") if sw.get(k) is not None]
    signs = []
    if ((pct is not None and pct < limit(row, "swap_mem_avail_pct", heavy))
            or (mb is not None and mb < limit(row, "swap_mem_avail_gb", heavy) * 1024)):
        signs.append(f"memory {mb / 1024:.1f} GB free" if mb is not None else f"memory {pct:.0f} % free")
    if rates and sum(rates) >= limit(row, "swap_io_pages_s", heavy):
        signs.append(f"swapping {sum(rates):.0f} pages/s")
    if signs:
        return f"swap {used:.0f} % full and {', '.join(signs)}", True
    return None, bool(rates) or pct is not None or mb is not None


def judge(m, row, heavy=False):
    """→ (state, reasons, unmeasured). state: room | hold | unknown."""
    if not m:
        return "unknown", [], ["the machine"]
    reasons, unmeasured = [], []
    cores = m.get("cores") or 0
    free = free_cores(m)
    if free is not None:
        lim = limit(row, "free_cores", heavy, cores)
        if free < lim:
            reasons.append(f"load {m['load']['5m']:.1f} on {cores} cores ({free:.1f} free, needs {lim:.0f})")
    else:
        unmeasured.append("load")
    t = m.get("temp_c")
    if t is not None:
        lim = limit(row, "temp_c", heavy)
        if t >= lim:
            reasons.append(f"CPU at {t:.0f} °C (limit {lim:.0f} °C){cap_note(m)}")
    else:
        unmeasured.append("heat")
    mem = m.get("memory") or {}
    if mem.get("available_pct") is not None:
        lim = limit(row, "mem_avail_pct", heavy)
        if mem["available_pct"] < lim:
            reasons.append(f"memory {mem['available_mb'] / 1024:.1f} GB free of {mem['total_mb'] / 1024:.0f} GB "
                           f"({mem['available_pct']:.0f} %, limit {lim:.0f} %)")
    else:
        unmeasured.append("memory")
    why, judged = swap_pressure(m, row, heavy)
    if why:
        reasons.append(why)
    elif not judged:
        unmeasured.append("swap pressure")
    gtemp, gfree = gpu_reading(m)  # a machine with no GPU has nothing to judge here
    if gtemp is not None and gtemp >= limit(row, "gpu_temp_c", heavy):
        reasons.append(f"GPU at {gtemp:.0f} °C (limit {limit(row, 'gpu_temp_c', heavy):.0f} °C)")
    lim = limit(row, "gpu_mem_free_pct", heavy)
    if lim is not None and gfree is not None and gfree < lim:
        reasons.append(f"GPU memory {gfree:.0f} % free (needs {lim:.0f} %)")
    if reasons:
        return "hold", reasons, unmeasured
    return "room", [], unmeasured


def strain(m, row):
    """→ (strained, clear). `strained` lists why running work must be paused now; `clear` is True only when every
    reading has fallen back under its line by a margin, so a paused worker is resumed without flapping."""
    why, clear = [], True
    if not m:
        return why, False
    cores = m.get("cores") or 0
    load = m.get("load") or {}
    if cores and load.get("5m") is not None:
        lim = limit(row, "chill_load_per_core", False) * cores
        if load["5m"] >= lim and load.get("1m", load["5m"]) >= lim:  # still rising or holding, not falling off
            why.append(f"load {load['5m']:.1f} on {cores} cores")
        clear = clear and load["5m"] < cores and load.get("1m", load["5m"]) < cores
    for label, value, name in (("CPU", m.get("temp_c"), "temp_c"), ("GPU", gpu_reading(m)[0], "gpu_temp_c")):
        if value is not None:
            lim = limit(row, name, False)
            if value >= lim:
                why.append(f"{label} at {value:.0f} °C" + (cap_note(m) if label == "CPU" else ""))
            clear = clear and value < lim - 5
    avail = (m.get("memory") or {}).get("available_pct")
    if avail is not None:
        if avail < limit(row, "mem_avail_pct", False):
            why.append(f"memory {avail:.0f} % free")
        clear = clear and avail >= limit(row, "mem_avail_pct", True)
    swapped, _ = swap_pressure(m, row)  # the same rule as the hold: a full but idle swap pauses nobody
    if swapped:
        why.append(swapped)
    return why, clear and not why


def card(host, m, err, row, me):
    budget = budget_of(row)
    agents = (m or {}).get("agents") or {}
    state, reasons, unmeasured = judge(m, row)
    hstate, hreasons, _ = judge(m, row, heavy=True)
    if err:
        state, hstate = "unknown", "unknown"
    out = {
        "host": host,
        "here": host == me,
        "reachable": m is not None,
        "error": err,
        "state": state,
        "reasons": reasons,
        "heavy_state": hstate,
        "heavy_reasons": hreasons,
        "unmeasured": unmeasured,
        "budget": budget,
        "budget_source": f"hosts.{host}.builders" if budget else "no budget recorded",
        "agents_total": agents.get("total"),
        "workers": workers_of(m),
        "free_cores": free_cores(m),
        "chill": (m or {}).get("chill"),
        "slots_left": (budget - workers_of(m)) if budget and workers_of(m) is not None else None,
    }
    if m:
        for k in ("measured_at", "cores", "load", "temp_c", "memory", "swap", "disk", "gpus", "agents"):
            out[k] = m.get(k)
    return out


def cache_path(home, kind):
    base = os.environ.get("XDG_RUNTIME_DIR") or os.environ.get("TMPDIR") or "/tmp"
    tag = hashlib.sha1(home.encode()).hexdigest()[:10]  # keyed by the home: a test's fake home never meets the fleet's
    return os.path.join(base, f"ymir-room-{kind}.{os.getuid()}.{tag}.json")


def fleet(home, fresh=False):
    me = this_host()
    cp = cache_path(home, "fleet")
    if not fresh and CACHE_TTL > 0 and not os.environ.get("YMIR_ROOM_FIXTURE"):
        try:
            st = os.stat(cp)
            if st.st_uid == os.getuid() and time.time() - st.st_mtime < CACHE_TTL:
                return json.load(open(cp))
        except (OSError, ValueError):
            pass
    hosts = registry(home)
    names = fleet_hosts(hosts, me)

    def one(h):
        row = hosts.get(h) or {}
        if h == me:
            try:
                return card(h, measure_here(), None, row, me)
            except Exception as e:  # noqa: BLE001 — a measurement that fails is named, never raised
                return card(h, None, f"this machine could not be measured ({e})", row, me)
        m, err = measure_far(h, road_of(row))
        return card(h, m, err, row, me)

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(names))) as ex:
        cards = list(ex.map(one, names))
    doc = {"generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "from": me, "machines": cards,
           "limits": {k: {"default": v[0], "heavy": v[1]} for k, v in LIMITS.items()}}  # free_cores heavy: a quarter
    if not os.environ.get("YMIR_ROOM_FIXTURE"):
        try:
            tmp = cp + f".{os.getpid()}"
            with open(tmp, "w") as fh:
                json.dump(doc, fh)
            os.replace(tmp, cp)
        except OSError:
            pass
    return doc


def measured(c):
    """A row the adaptive governor wrote: it carries free_cores. A row from an older release does not, and its
    'room' was a fixed worker count, not a measurement, so it is never picked."""
    return "free_cores" in c


def unmeasured_hosts(doc, me):
    """Hosts whose row comes from an older release: unknown, named, never counted as room."""
    return [c.get("host") for c in doc.get("machines", []) if c.get("host") != me and not measured(c)]


def score(c, row=None, heavy=False):
    """How much room a machine has, as one number: its free cores, discounted by how little memory is left and by
    how close it runs to its heat line. A machine with many idle cores but 12 % memory, or one at 85 °C, ranks below
    a quieter one with fewer. A reading nobody measured counts as half, never as full. The worker count is not read."""
    free = max(0.0, float(c.get("free_cores") or 0))
    mem = ((c.get("memory") or {}).get("available_pct"))
    mem_f = 0.5 if mem is None else max(0.0, min(1.0, mem / 100.0))
    t, lim = c.get("temp_c"), limit(row, "temp_c", heavy)
    heat_f = 0.5 if t is None else max(0.0, min(1.0, (lim - t) / lim))
    return round(free * (0.5 + 0.5 * mem_f) * (0.5 + 0.5 * heat_f), 2)


def placements(doc, me, heavy=False, exclude=(), hosts=None):
    """Every measured fleet machine with room but this one and those excluded, roomiest first (score()). A row from
    an older release (measured() is false) is never a placement."""
    key = "heavy_state" if heavy else "state"
    hosts = hosts or {}
    pick = [c for c in doc["machines"] if c.get("host") != me and c.get("host") not in exclude and measured(c)
            and c.get(key, c.get("state")) == "room"]
    for c in pick:
        c["score"] = score(c, hosts.get(c["host"]), heavy)
    pick.sort(key=lambda c: (-c["score"], c["host"]))
    return pick


def best_elsewhere(doc, me, heavy=False, hosts=None):
    pick = placements(doc, me, heavy, hosts=hosts)
    return pick[0] if pick else None


# ── claims (the board's second half) ─────────────────────────────────────────
def claims(home):
    root = Path(home) / "state" / "claims"
    stale = int(os.environ.get("CLAIM_STALE_SECONDS", "7200"))
    keep_done = int(os.environ.get("YMIR_BOARD_DONE_HOURS", "24")) * 3600
    now = time.time()
    out = []
    hidden = [0]
    if not root.is_dir():
        return out, 0
    for f in sorted(root.glob("*/*")):
        if not f.is_file():
            continue
        kv = {}
        try:
            for line in f.read_text(errors="replace").splitlines():
                k, sep, v = line.partition("=")
                if sep:
                    kv.setdefault(k, v)
        except OSError:
            continue
        st = kv.get("state", "")

        def ts(s):
            try:
                return calendar.timegm(time.strptime(s, "%Y-%m-%dT%H:%M:%SZ"))
            except (ValueError, TypeError):
                return 0

        hb = ts(kv.get("heartbeat"))
        updated = max(hb, ts(kv.get("updated")), ts(kv.get("finished")), ts(kv.get("released")))
        if st == "held":
            state = "stale" if now - max(hb, ts(kv.get("updated"))) > stale else "held"
            if state == "stale" and now - updated > keep_done:
                hidden[0] += 1  # silent for a day: counted, not listed (a claim nobody released is not work in hand)
                continue
        elif st == "done":
            state = "done"
            if now - updated > keep_done:
                continue
        elif st == "released":
            state = "released"
            if now - updated > keep_done:
                continue
        else:
            continue  # an open job piece nobody holds is the job board's, not this one
        out.append({
            "key": kv.get("key"), "role": kv.get("role"), "state": state, "seat": kv.get("seat"),
            "machine": kv.get("machine") or (kv.get("seat") or "").split(":")[0] or None,
            "errand": kv.get("errand"), "agent": kv.get("agent"), "thread": kv.get("thread"),
            "project": kv.get("project"), "repo": kv.get("repo"), "branch": kv.get("branch"),
            "task": kv.get("task"), "progress": kv.get("progress"), "pct": kv.get("pct"),
            "waiting": kv.get("waiting"), "pr": kv.get("pr"), "started": kv.get("started"),
            "heartbeat": kv.get("heartbeat"), "updated": kv.get("updated"), "finished": kv.get("finished"),
            "age_s": int(now - updated) if updated else None,
        })
    order = {"held": 0, "stale": 1, "done": 2, "released": 3}
    out.sort(key=lambda c: (order.get(c["state"], 9), c["age_s"] if c["age_s"] is not None else 1e9))
    return out, hidden[0]


# ── printing ─────────────────────────────────────────────────────────────────
def q(v):
    return '"' + str("" if v is None else v).replace('"', "'") + '"'


def gb(mb):
    return "?" if mb is None else f"{mb / 1024:.1f}"


def toon_machines(cards):
    print(f"room[{len(cards)}]{{host,state,cores,free_cores,load5,temp_c,mem_free_gb,swap_used_pct,gpu,agents,budget,slots_left}}:")
    for c in cards:
        if not c["reachable"]:
            print(f"  {q(c['host'])},\"unknown\",,,,,,,,,{q(c['budget'])},")
            continue
        if not measured(c):
            print(f"  {q(c.get('host'))},\"unknown (an older release: not measured)\",,,,,,,,,{q(c.get('budget'))},")
            continue
        g = c.get("gpus") or []
        gpu = "; ".join(f"{x.get('use_pct')}% {gb(x.get('mem_used_mb'))}/{gb(x.get('mem_total_mb'))} GB"
                        + (f" {x['temp_c']:.0f}°C" if x.get("temp_c") is not None else "") for x in g) or "none"
        k = (c.get("agents") or {}).get("by_kind") or {}
        ag = f"{c['workers']} workers ({k.get('cloudroom', 0)} cloudroom, {k.get('ymir', 0)} ymir) + {k.get('other', 0)} other"
        print("  " + ",".join(q(x) for x in (
            c.get("host"), c.get("state"), c.get("cores"), c.get("free_cores"), (c.get("load") or {}).get("5m"), c.get("temp_c"),
            gb((c.get("memory") or {}).get("available_mb")), (c.get("swap") or {}).get("used_pct"), gpu, ag,
            c["budget"] if c["budget"] else "unset", c["slots_left"] if c["slots_left"] is not None else "-")))
    for c in cards:
        ch = c.get("chill") or {}
        for p in ch.get("paused") or []:
            print(f"paused,{c['host']},{p['name']},{p['why']},since {p['since']}")
        for p in ch.get("hand_over") or []:
            print(f"hand-over,{c['host']},{p['name']},{p['why']}")
        if c["error"]:
            print(f"silent,{c['host']},{c['error']}")
        for r in c["reasons"]:
            print(f"hold,{c['host']},{r}")
        if c["reachable"] and not c["budget"]:
            print(f"detail,{c['host']},no builder budget recorded (hosts.{c['host']}.builders)")


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    home, verb, args = argv[0], argv[1], argv[2:]
    set_home(home)
    js, fresh, heavy = "--json" in args, "--fresh" in args, "--heavy" in args
    me = this_host()
    hosts = registry(home)

    if verb == "here":
        c = card(me, measure_here(), None, hosts.get(me) or {}, me)
        if js:
            print(json.dumps(c))
        else:
            toon_machines([c])
        return 0

    if verb == "fleet":
        doc = fleet(home, fresh)
        if js:
            print(json.dumps(doc))
        else:
            toon_machines(doc["machines"])
        return 0

    if verb == "board":
        doc = fleet(home, fresh)
        doc["claims"], doc["stale_hidden"] = claims(home)
        if js:
            print(json.dumps(doc))
        else:
            toon_machines(doc["machines"])
            cl = doc["claims"]
            if doc["stale_hidden"]:
                print(f"detail,{doc['stale_hidden']} claim(s) silent for over a day are counted, not listed")
            print(f"board[{len(cl)}]{{key,state,machine,agent,progress,pct,waiting,pr}}:")
            for c in cl:
                print("  " + ",".join(q(c[k]) for k in ("key", "state", "machine", "agent", "progress", "pct",
                                                         "waiting", "pr")))
        return 0

    if verb == "check":
        row = hosts.get(me) or {}
        try:
            m = measure_here()
        except Exception as e:  # noqa: BLE001
            m = None
            print(f"governor: this machine could not be measured ({e})", file=sys.stderr)
        state, reasons, unmeasured = judge(m, row, heavy)
        what = "heavy job" if heavy else "worker"
        result = {"host": me, "kind": what, "state": state, "reasons": reasons, "unmeasured": unmeasured,
                  "budget": budget_of(row), "agents": ((m or {}).get("agents") or {}).get("total"), "workers": workers_of(m)}
        if state == "hold":
            fdoc = fleet(home)
            alt = best_elsewhere(fdoc, me, heavy, hosts)
            result["unmeasured_hosts"] = unmeasured_hosts(fdoc, me)
            result["elsewhere"] = alt["host"] if alt else None
            result["elsewhere_slots"] = alt.get("slots_left") if alt else None
            result["elsewhere_free_cores"] = (alt.get("free_cores") or 0) if alt else None
        if js:
            print(json.dumps(result))
        else:
            print(f"governor[1]{{host,kind,state,workers,agents,budget}}:")
            print("  " + ",".join(q(x) for x in (me, what, state, result["workers"], result["agents"],
                                                 result["budget"] or "unset")))
            for r in reasons:
                print(f"hold,{r}")
            if state == "hold":
                if result.get("elsewhere"):
                    print(f"elsewhere,{result['elsewhere']},has room ({result['elsewhere_free_cores']:.0f} free cores)")
                else:
                    um = result.get("unmeasured_hosts") or []
                    tail = f"; unknown (an older release, not counted): {' '.join(str(h) for h in um)}" if um else ""
                    print(f"elsewhere,none,no fleet machine has room now; wait for one to cool{tail}")
            if unmeasured and state != "unknown":
                print(f"detail,not measured here: {', '.join(unmeasured)}")
            if state == "unknown":
                print("detail,this machine could not be measured; nothing was judged")
        return {"room": 0, "hold": 3}.get(state, 4)

    if verb == "place":
        # where a held errand goes: every machine with room, roomiest first; --exclude names machines already tried
        exclude = set()
        if "--exclude" in args:
            i = args.index("--exclude")
            exclude = {h.strip() for h in (args[i + 1] if i + 1 < len(args) else "").split(",") if h.strip()}
        doc = fleet(home, fresh)
        pick = placements(doc, me, heavy, exclude, hosts)
        held = [c["host"] for c in doc["machines"] if c["host"] != me and c["host"] not in exclude and c not in pick]
        if js:
            print(json.dumps({"from": me, "excluded": sorted(exclude), "held": held,
                              "machines": [{k: c.get(k) for k in ("host", "score", "free_cores", "cores", "temp_c",
                                                                   "memory", "slots_left")} for c in pick]}))
        else:
            print(f"place[{len(pick)}]{{host,score,free_cores,mem_free_pct,temp_c}}:")
            for c in pick:
                print("  " + ",".join(q(x) for x in (c["host"], c["score"], c["free_cores"],
                                                     (c.get("memory") or {}).get("available_pct"), c.get("temp_c"))))
            for h in held:
                print(f"held,{h},no room or no answer")
        return 0 if pick else 3

    print(f"room: unknown verb {verb} (here | fleet | check | board | place)", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
