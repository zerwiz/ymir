#!/usr/bin/env python3
"""room_measure.py — how much room THIS machine has, measured, never assumed (plan 419 parts 6-8).

Prints one JSON object: cores, load, CPU temperature, memory, swap, disk, GPU, and the agents running here
(Ymir's herdr workers, Cloudroom threads and any other harness), each counted from /proc.

It is self-contained on purpose: `room.sh --fleet` pipes this file over SSH to a machine whose pin does not carry it
yet (`ssh <road> python3 - < room_measure.py`), so it reads nothing from the home and imports only the standard library.

An agent is a harness ROOT process (claude, codex, pi, opencode, grok, kimi, hermes) whose parent is not a harness:
a harness's own helpers are not agents. It is a Cloudroom thread when its environment carries ROOM_THREAD_ID or its
executable is Cloudroom's; a Ymir worker when it stands in a Yggdrasil worktree (/.yggdrasil/); otherwise "other"
(a person's own session, the helm). The order matters: the thread's env, then the worktree, then the executable — a
word in an argument (a brief, a document path) never makes a seat a thread. Every one of them costs the machine
memory and CPU, so every one is counted.

A value that cannot be read is null, never zero (a null is "not measured", a zero is a measurement).
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import time

# --help is answered before anything runs, by every entry script (bin/gates/help-line.py)
if __name__ == "__main__" and sys.argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

PROC = os.environ.get("ROOM_PROC", "/proc")
SYS = os.environ.get("ROOM_SYS", "/sys")
HARNESS = {"claude", "codex", "pi", "opencode", "grok", "kimi", "hermes"}
SAMPLE = float(os.environ.get("ROOM_SAMPLE_S", "0.5"))  # the CPU sample that says who is at heavy work
CPU_CHIPS = ("k10temp", "coretemp", "zenpower", "cpu_thermal", "acpitz", "soc_thermal")
# A turbo CPU swings 30 °C within seconds, so heat is judged on a short window of samples, never on one reading.
HEAT_WINDOW_S = 60
HEAT_EXTRA = 4            # samples taken here when a warm reading has too little history to be judged
HEAT_WARM_C = 80.0
HEAT_GAP_S = float(os.environ.get("ROOM_HEAT_GAP_S", "1.5"))


def read(path, default=None):
    try:
        with open(path, "rb") as fh:
            return fh.read().decode("utf-8", "replace")
    except OSError:
        return default


def cores():
    try:
        return len(os.sched_getaffinity(0))
    except (AttributeError, OSError):
        return os.cpu_count()


def load():
    raw = read(os.path.join(PROC, "loadavg"))
    if not raw:
        return None
    p = raw.split()
    return {"1m": float(p[0]), "5m": float(p[1]), "15m": float(p[2])}


def meminfo():
    raw = read(os.path.join(PROC, "meminfo"))
    if not raw:
        return None, None
    kv = {}
    for line in raw.splitlines():
        k, _, v = line.partition(":")
        try:
            kv[k.strip()] = int(v.split()[0])  # kB
        except (ValueError, IndexError):
            pass
    mb = lambda k: round(kv[k] / 1024) if k in kv else None
    mem = {"total_mb": mb("MemTotal"), "available_mb": mb("MemAvailable")}
    if mem["total_mb"] and mem["available_mb"] is not None:
        mem["available_pct"] = round(100 * mem["available_mb"] / mem["total_mb"], 1)
    swap = {"total_mb": mb("SwapTotal"), "free_mb": mb("SwapFree")}
    if swap["total_mb"]:
        swap["used_pct"] = round(100 * (swap["total_mb"] - (swap["free_mb"] or 0)) / swap["total_mb"], 1)
    elif swap["total_mb"] == 0:
        swap["used_pct"] = 0.0
    return mem, swap


SWAP_WINDOW = float(os.environ.get("ROOM_SWAP_WINDOW_S", "1"))  # the least time the swap traffic is measured over
CPU_CHIPS = ("k10temp", "coretemp", "zenpower", "cpu_thermal", "acpitz", "soc_thermal")


def swap_counters():
    """→ (pages swapped in, pages swapped out) since boot, or None."""
    kv = dict(line.split()[:2] for line in (read(os.path.join(PROC, "vmstat"), "") or "").splitlines() if " " in line)
    try:
        return int(kv["pswpin"]), int(kv["pswpout"])
    except (KeyError, ValueError):
        return None


def swap_rates(before, after, seconds):
    """→ {in_pages_s, out_pages_s}; empty when the counters could not be read (not measured, never zero)."""
    if not before or not after or seconds <= 0:
        return {}
    return {k: round(max(0, b - a) / seconds, 1) for k, a, b in zip(("in_pages_s", "out_pages_s"), before, after)}


def cpu_temp():
    """The hottest CPU sensor in °C: hwmon chips named for a CPU first, then the thermal zones."""
    best = None
    base = os.path.join(SYS, "class", "hwmon")
    try:
        mons = sorted(os.listdir(base))
    except OSError:
        mons = []
    for mon in mons:
        name = (read(os.path.join(base, mon, "name"), "") or "").strip()
        if name not in CPU_CHIPS:
            continue
        try:
            files = os.listdir(os.path.join(base, mon))
        except OSError:
            continue
        for f in files:
            if f.startswith("temp") and f.endswith("_input"):
                try:
                    t = int((read(os.path.join(base, mon, f), "") or "").strip()) / 1000
                except ValueError:
                    continue
                if 0 < t < 150:
                    best = t if best is None else max(best, t)
    if best is None:
        zones = os.path.join(SYS, "class", "thermal")
        try:
            for z in os.listdir(zones):
                if not z.startswith("thermal_zone"):
                    continue
                try:
                    t = int((read(os.path.join(zones, z, "temp"), "") or "").strip()) / 1000
                except ValueError:
                    continue
                if 0 < t < 150:
                    best = t if best is None else max(best, t)
        except OSError:
            pass
    return None if best is None else round(best, 1)


def power_cap_zone():
    """The CPU package's powercap zone (intel-rapl, or an AMD kernel's) → its directory, or None."""
    base = os.path.join(SYS, "class", "powercap")
    try:
        # the MMIO view of the package (intel-rapl-mmio:N) has its own limits and no readable counter: not the road
        zones = sorted(z for z in os.listdir(base) if z.count(":") == 1 and "mmio" not in z)
    except OSError:
        return None
    for z in zones:
        if (read(os.path.join(base, z, "name"), "") or "").strip().startswith("package"):
            return os.path.join(base, z)
    return os.path.join(base, zones[0]) if zones else None


def energy_uj(zone):
    try:
        return int((read(os.path.join(zone, "energy_uj"), "") or "").strip())
    except ValueError:
        return None


def power_cap(zone, before, seconds):
    """The package's limits (W) and the live watts over the window, each None when not read. None when the machine
    has no powercap zone at all (a platform without RAPL, or an older release that did not report it)."""
    if not zone:
        return None
    out = {"pl1_w": None, "pl2_w": None, "watts": None}
    for n in range(4):
        name = (read(os.path.join(zone, f"constraint_{n}_name"), "") or "").strip()
        key = {"long_term": "pl1_w", "short_term": "pl2_w"}.get(name)
        if not key:
            continue
        try:
            out[key] = round(int((read(os.path.join(zone, f"constraint_{n}_power_limit_uw"), "") or "").strip()) / 1e6, 1)
        except ValueError:
            pass
    after = energy_uj(zone)
    if before is not None and after is not None and seconds > 0:
        delta = after - before
        if delta < 0:  # the counter wrapped
            try:
                delta += int((read(os.path.join(zone, "max_energy_range_uj"), "") or "").strip())
            except ValueError:
                delta = -1
        if delta >= 0:
            out["watts"] = round(delta / 1e6 / seconds, 1)
    return out


def heat_state_path():
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return os.environ.get("YMIR_HEAT_STATE") or os.path.join(base, "ymir", "governor-heat.json")


def heat_window(now_c):
    """→ the mean CPU temperature over the last HEAT_WINDOW_S seconds, this reading included. The samples are kept
    in one tiny state file; a state that cannot be read or written leaves the samples taken now."""
    if now_c is None:
        return None
    path, now = heat_state_path(), time.time()
    try:
        samples = [(float(at), float(c)) for at, c in json.loads(read(path) or "[]")
                   if 0 <= now - float(at) <= HEAT_WINDOW_S]
    except (ValueError, TypeError):
        samples = []
    samples.append((now, now_c))
    if now_c >= HEAT_WARM_C and len(samples) <= HEAT_EXTRA:
        for _ in range(HEAT_EXTRA):
            time.sleep(HEAT_GAP_S)
            c = cpu_temp()
            if c is not None:
                samples.append((time.time(), c))
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = f"{path}.{os.getpid()}"
        with open(tmp, "w") as fh:
            json.dump(samples[-60:], fh)
        os.replace(tmp, path)
    except OSError:
        pass
    return round(sum(c for _, c in samples) / len(samples), 1)


def gpus():
    out = []
    if shutil.which("nvidia-smi"):
        try:
            r = subprocess.run(
                ["nvidia-smi", "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu",
                 "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=8)
            for line in r.stdout.strip().splitlines():
                p = [x.strip() for x in line.split(",")]
                if len(p) < 5:
                    continue
                num = lambda s: None if s in ("", "[N/A]", "N/A") else float(s)
                out.append({"name": p[0], "use_pct": num(p[1]), "mem_used_mb": num(p[2]),
                            "mem_total_mb": num(p[3]), "temp_c": num(p[4])})
        except (OSError, subprocess.SubprocessError):
            pass
    drm = os.path.join(SYS, "class", "drm")
    try:
        cards = sorted(c for c in os.listdir(drm) if c.startswith("card") and "-" not in c)
    except OSError:
        cards = []
    for c in cards:
        dev = os.path.join(drm, c, "device")
        busy = read(os.path.join(dev, "gpu_busy_percent"))
        if busy is None:
            continue  # not an AMD card with its own counters (an NVIDIA card is read above)
        used = read(os.path.join(dev, "mem_info_vram_used"))
        total = read(os.path.join(dev, "mem_info_vram_total"))
        mb = lambda s: round(int(s) / 1048576) if s and s.strip().isdigit() else None
        out.append({"name": c, "use_pct": float(busy.strip() or 0), "mem_used_mb": mb(used),
                    "mem_total_mb": mb(total), "temp_c": None})
    return out


def disk():
    out = {}
    for label, path in (("root", "/"), ("home", os.path.expanduser("~"))):
        try:
            u = shutil.disk_usage(path)
            out[label] = {"free_gb": round(u.free / 1e9, 1), "used_pct": round(100 * u.used / u.total, 1)}
        except OSError:
            out[label] = None
    return out


def processes():
    """→ {pid: {comm, ppid, ticks, start}} for every process /proc shows, or None."""
    procs = {}
    try:
        pids = [p for p in os.listdir(PROC) if p.isdigit()]
    except OSError:
        return None
    for pid in pids:
        stat = read(os.path.join(PROC, pid, "stat"))
        if not stat:
            continue
        try:
            comm = stat[stat.index("(") + 1:stat.rindex(")")]
            f = stat[stat.rindex(")") + 2:].split()
            row = {"comm": comm, "ppid": int(f[1]), "state": f[0], "ticks": 0, "start": 0}
        except (ValueError, IndexError):
            continue
        try:
            row["ticks"], row["start"] = int(f[11]) + int(f[12]), int(f[19])
        except (ValueError, IndexError):
            pass
        procs[pid] = row
    return procs


def descendants(procs, root):
    """Every pid below `root` (not `root` itself)."""
    kids = {}
    for pid, p in procs.items():
        kids.setdefault(str(p["ppid"]), []).append(pid)
    out, queue = [], [str(root)]
    while queue:
        for kid in kids.get(queue.pop(), []):
            if kid not in out:
                out.append(kid)
                queue.append(kid)
    return out


def rss_mb(pid):
    for line in (read(os.path.join(PROC, pid, "status"), "") or "").splitlines():
        if line.startswith("VmRSS:"):
            try:
                return round(int(line.split()[1]) / 1024)
            except (ValueError, IndexError):
                return None
    return None


def heavy(procs, later, root):
    """Is this agent at heavy work now: a build-nice step under it, half a core or more, or 2 GB or more."""
    tree = [str(root)] + descendants(procs, root)
    if any("/ymir-build-" in (read(os.path.join(PROC, p, "cgroup"), "") or "") for p in tree[1:]):
        return True
    ticks = sum(later[p]["ticks"] - procs[p]["ticks"] for p in tree if p in later and p in procs)
    if SAMPLE > 0 and ticks / os.sysconf("SC_CLK_TCK") / SAMPLE >= 0.5:
        return True
    return sum(rss_mb(p) or 0 for p in tree) >= 2048


def agents():
    """Every harness root process on the machine, sorted by kind."""
    procs = processes()
    if procs is None:
        return None
    time.sleep(SAMPLE)
    later = processes() or {}
    rows = []
    for pid, p in procs.items():
        comm, ppid = p["comm"], p["ppid"]
        if comm not in HARNESS:
            continue
        if procs.get(str(ppid), {}).get("comm") in HARNESS:
            continue  # a harness's own child is not a second agent
        cmd = (read(os.path.join(PROC, pid, "cmdline"), "") or "").replace("\0", " ").strip()
        env = read(os.path.join(PROC, pid, "environ"), "") or ""
        try:
            cwd = os.readlink(os.path.join(PROC, pid, "cwd"))
        except OSError:
            cwd = ""
        thread = ""
        for item in env.split("\0"):
            if item.startswith("ROOM_THREAD_ID="):
                thread = item.split("=", 1)[1]
        exe = (cmd.split(" ", 1)[0] if cmd else "").lower()
        # The thread's own env says it first; a Ymir worker stands in a Yggdrasil worktree; only then does the
        # executable name Cloudroom — a word in some argument (a brief, a path) does not make a seat a thread.
        if thread:
            kind = "cloudroom"
        elif "/.yggdrasil/" in cwd:
            kind = "ymir"
        elif "cloudroom" in exe:
            kind = "cloudroom"
        else:
            kind = "other"
        rows.append({"pid": int(pid), "harness": comm, "kind": kind, "thread": thread or None,
                     "cwd": os.path.basename(cwd.rstrip("/")) if cwd else None, "rss_mb": rss_mb(pid),
                     "start": p["start"], "heavy": heavy(procs, later, pid)})
    rows.sort(key=lambda r: (r["kind"], r["pid"]))
    count = {"cloudroom": 0, "ymir": 0, "other": 0}
    for r in rows:
        count[r["kind"]] += 1
    return {"total": len(rows), "by_kind": count, "list": rows}


def chill():
    """What the governor paused here (bin/fleet/chill.py writes it), so the board sees it over ssh too."""
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    try:
        return json.loads(read(os.environ.get("YMIR_CHILL_STATE") or os.path.join(base, "ymir", "governor-chill.json")) or "")
    except ValueError:
        return None


def main():
    mem, swap = meminfo()
    now_c = cpu_temp()
    before, start = swap_counters(), time.monotonic()
    zone = power_cap_zone()
    e0 = energy_uj(zone) if zone else None
    who = agents()  # it samples the CPU over SAMPLE seconds: the swap window runs alongside
    time.sleep(max(0.0, SWAP_WINDOW - (time.monotonic() - start)))
    rates = swap_rates(before, swap_counters(), time.monotonic() - start)
    if swap is not None:
        swap.update(rates)
    now_c = cpu_temp()
    doc = {
        "host": socket.gethostname().split(".")[0].lower(),
        "measured_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "cores": cores(),
        "load": load(),
        "temp_c": heat_window(now_c),
        "temp_now_c": now_c,
        "power_cap": power_cap(zone, e0, time.monotonic() - start),
        "memory": mem,
        "swap": swap,
        "disk": disk(),
        "gpus": gpus(),
        "agents": who,
        "chill": chill(),
    }
    json.dump(doc, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
