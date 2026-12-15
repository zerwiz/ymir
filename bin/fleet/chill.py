#!/usr/bin/env python3
"""chill.py — the governor acts on RUNNING work: it pauses a heavy worker on a strained machine and resumes it
when the readings fall back (plan 419 part 7). One pass; `governor.sh chill` and the governor-chill timer run it.

  chill.py <home> <state dir>          one pass: pause one, resume one, or nothing
  chill.py <home> <state dir> thaw     resume everything this governor paused
  chill.py <home> <state dir> forget <errand> [<worktree>]
                                       the errand is closed: kill what was paused of it and drop it from the list

WHAT IS PAUSED. The youngest worker at heavy work (a Cloudroom thread or a Ymir worker, never "other"). Its
harness keeps running, so its pane and its road stay alive; every process BELOW it gets SIGSTOP, and SIGCONT when
the machine cools. One worker a pass. The lines are room.strain(); a worker paused longer than
YMIR_CHILL_MAX_PAUSE_S (900) is resumed once heat and load are fine, also while memory or swap stay low, and
is left running as long again unless heat or load return: memory that pausing cannot free never holds it for good.

NEVER TOUCHED: the arm holder and its session (the arm lease's pid= and session=), this pass's own ancestors, any
process the measurement did not count as a worker, another user's process. While a desk call is on
(bin/desk/in-call.sh holder) nothing is paused. A worker that cannot be paused is NAMED on the board to hand over.

Every act goes to <state>/governor.log, the chill state the board reads, and the operator (bin/notify/send.sh).
Env: YMIR_GOVERNOR=off resumes everything and judges nothing · YMIR_CHILL_NOTIFY / YMIR_CHILL_IN_CALL name other
doors (tests).
Exit: 0 the pass ran · 4 the machine could not be measured.
"""
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

if __name__ == "__main__" and sys.argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))  # python -I leaves the script's own directory off the path
import room  # noqa: E402
import room_measure as measure  # noqa: E402

ROOT = HERE.parents[1]
MAX_PAUSE = int(os.environ.get("YMIR_CHILL_MAX_PAUSE_S", "900"))


def stamp(t=None):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


def name_of(w):
    return w.get("thread") or w.get("cwd") or f"pid {w.get('pid')}"


def protected(state_dir):
    """The pids nobody pauses: the arm holder, its session, and this pass's own ancestors."""
    pids = set()
    lease = os.environ.get("RODD_ARM_LEASE") or os.path.join(state_dir, ".arm.lease")
    try:
        for word in Path(lease).read_text().split():
            k, _, v = word.partition("=")
            if k in ("pid", "session") and v.isdigit():
                pids.add(v)
    except OSError:
        pass
    procs = measure.processes() or {}
    p = str(os.getpid())
    while p in procs and p != "1":
        pids.add(p)
        p = str(procs[p]["ppid"])
    return pids


def in_call():
    door = os.environ.get("YMIR_CHILL_IN_CALL") or str(ROOT / "bin" / "desk" / "in-call.sh")
    try:
        r = subprocess.run(["bash", door, "holder"], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return ""
    return r.stdout.strip()


def stop_below(w, keep, procs):
    """SIGSTOP everything below the worker's harness. → ([[pid, start]] stopped, why not)."""
    pid = str(w.get("pid"))
    if pid not in procs or (w.get("start") and procs[pid]["start"] != w["start"]):
        return [], "its process is gone"
    below = measure.descendants(procs, pid)
    if keep & set([pid] + below):
        return [], "protected"
    done, refused = [], 0
    for p in below:
        if procs[p]["state"] in "TZ":
            continue
        try:
            os.kill(int(p), signal.SIGSTOP)
            done.append([int(p), procs[p]["start"]])
        except ProcessLookupError:
            pass
        except OSError:
            refused += 1
    if done:
        return done, ""
    return [], "its processes refused the signal" if refused else "nothing runs below its harness to pause"


def resume(entry):
    procs = measure.processes() or {}
    for pid, start in entry.get("pids", []):
        p = procs.get(str(pid))
        if p and p["start"] == start:  # a reused pid is somebody else's
            try:
                os.kill(pid, signal.SIGCONT)
            except OSError:
                pass


def under(pid, worktree):
    try:
        cwd = os.readlink(os.path.join(measure.PROC, str(pid), "cwd"))
    except OSError:
        return False
    return cwd == worktree or cwd.startswith(worktree + os.sep)


def forget(state_dir, errand, worktree):
    """A closed errand leaves the lists, and its stopped processes are KILLED: resumed, they would run again."""
    old = load()
    worktree = os.path.realpath(worktree) if worktree else ""

    def its(e):
        return e.get("name") == errand or bool(worktree) and any(
            under(p, worktree) for p in [e["pid"]] + [pid for pid, _ in e.get("pids", [])])

    paused, handed = old.get("paused") or [], old.get("hand_over") or []
    gone = [e for e in paused if its(e)]
    kept = [h for h in handed if not its(h)]
    if not gone and len(kept) == len(handed):
        return 0
    paused, handed = [e for e in paused if e not in gone], kept
    procs = measure.processes() or {}
    for e in gone:
        kill_entry(e, procs)
        log(state_dir, "closed", f"{e['name']}: its errand is closed; what was paused of it is killed")
    save(dict(old, updated=stamp(), paused=paused, hand_over=handed))
    return 0


def closed_errand_ids(state_dir):
    """The errand ids whose one lifecycle record is terminal (plan 438: state/errands/<id>.life)."""
    ids = set()
    root = Path(state_dir) / "errands"
    if not root.is_dir():
        return ids
    for path in root.glob("*.life"):
        try:
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                parts = line.split("\t", 2)
                if len(parts) >= 2 and parts[1].strip() in ("closed", "closed-by-hand", "vanished-by-hand"):
                    ids.add(path.stem)
                    break
        except OSError:
            continue
    return ids


def kill_entry(entry, procs):
    """Kill what was paused of an entry, never resume it (a closed errand stays closed)."""
    for pid, start in entry.get("pids", []):
        p = procs.get(str(pid))
        if p and p["start"] == start:  # a reused pid is somebody else's
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass


def log(state_dir, act, detail):
    line = f"{stamp()}\t{room.this_host()}\t{act}\tworker\t{detail}\n"
    try:
        os.makedirs(state_dir, exist_ok=True)
        with open(os.path.join(state_dir, "governor.log"), "a") as fh:
            fh.write(line)
    except OSError:
        pass
    print(f"chill,{act},{detail}")


def tell(severity, key, message):
    door = os.environ.get("YMIR_CHILL_NOTIFY") or str(ROOT / "bin" / "notify" / "send.sh")
    try:
        subprocess.run(["bash", door, "--source", "engine", "--severity", severity,
                        "--key", f"governor-{key}:{room.this_host()}", "--message", message],
                       capture_output=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as e:
        print(f"chill: the operator could not be told ({e})", file=sys.stderr)


def save(doc):
    path = room.chill_state_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = f"{path}.{os.getpid()}"
    with open(tmp, "w") as fh:
        json.dump(doc, fh)
    os.replace(tmp, path)


def load():
    try:
        with open(room.chill_state_path()) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return {}


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    home, state_dir = argv[0], argv[1]
    host = room.this_host()
    room.set_home(home)
    if argv[2:3] == ["forget"] and argv[3:4]:
        return forget(state_dir, argv[3], argv[4] if argv[4:5] else "")
    old = load()
    paused, handed = old.get("paused") or [], old.get("hand_over") or []
    # a closed errand leaves the paused list on EVERY pass, not only through the close door (plan 438, P-0179)
    closed_ids = closed_errand_ids(state_dir)
    if closed_ids:
        gone_closed = [e for e in paused if e.get("name") in closed_ids]
        if gone_closed:
            procs = measure.processes() or {}
            for e in gone_closed:
                kill_entry(e, procs)
                log(state_dir, "closed", f"{e['name']}: its errand is closed; what was paused of it is killed")
            paused = [e for e in paused if e not in gone_closed]
        handed = [h for h in handed if h.get("name") not in closed_ids]

    if argv[2:3] == ["thaw"] or os.environ.get("YMIR_GOVERNOR") == "off":
        for e in paused:
            resume(e)
            log(state_dir, "resume", f"{e['name']}: asked to thaw")
        save({"host": host, "updated": stamp(), "paused": [], "hand_over": []})
        return 0

    try:
        m = room.measure_here()
    except Exception as e:  # noqa: BLE001
        m = None
        print(f"chill: this machine could not be measured ({e})", file=sys.stderr)
    if not m:
        return 4
    row = room.registry(home).get(host) or {}
    why, clear = room.strain(m, row)
    workers = [w for w in ((m.get("agents") or {}).get("list") or []) if w.get("kind") in ("cloudroom", "ymir")]
    live = {w.get("pid") for w in workers}
    for e in [e for e in paused if e["pid"] not in live]:
        resume(e)  # the worker ended: nothing of it stays stopped
        paused.remove(e)
        log(state_dir, "gone", f"{e['name']}: it ended while paused")

    heat_or_load = any(not x.startswith(("memory", "swap")) for x in why)
    # a worker resumed as overdue is left running for as long again, unless heat or load come back
    spared = {k: t for k, t in (old.get("spared") or {}).items() if t > time.time()}
    cool = (m.get("temp_c") or 0) < room.limit(row, "temp_c", False) - 5 and (room.free_cores(m) or 0) > 0
    overdue = [e for e in paused if time.time() - e.get("at", 0) >= MAX_PAUSE]
    lift = None
    if overdue and not heat_or_load and (why or (cool and not clear)):
        lift = overdue[0]  # memory and swap are not freed by pausing: a pause never holds for good
        resume(lift)
        paused.remove(lift)
        spared[str(lift["pid"])] = time.time() + MAX_PAUSE
        log(state_dir, "resume", f"{lift['name']}: paused too long")
        tell("MEDIUM", f"resume:{lift['name']}", f"{host}: resumed {lift['name']} after {MAX_PAUSE // 60} minutes")

    if why and not lift:
        reason = "; ".join(why)
        keep = protected(state_dir)
        procs = measure.processes() or {}
        for e in paused:  # what a paused harness started since is paused too
            more, _ = stop_below(e, keep, procs)
            e["pids"] += more
        call = in_call()
        have = {e["pid"] for e in paused}
        named = {e["pid"] for e in handed}
        heavy = sorted((w for w in workers if w.get("heavy") and w["pid"] not in have and str(w["pid"]) not in keep
                        and (heat_or_load or str(w["pid"]) not in spared)),
                       key=lambda w: (w.get("start") or 0, w["pid"]), reverse=True)
        for w in heavy:
            pids, no = ([], "a desk call is on, so nothing is paused") if call else stop_below(w, keep, procs)
            if no == "protected":
                continue
            entry = {"pid": w["pid"], "start": w.get("start"), "name": name_of(w), "kind": w["kind"], "why": reason}
            if pids:
                paused.append(dict(entry, pids=pids, since=stamp(), at=time.time()))
                handed = [h for h in handed if h["pid"] != w["pid"]]
                log(state_dir, "pause", f"{entry['name']} ({w['kind']}): {reason}")
                tell("MEDIUM", f"pause:{entry['name']}", f"{host}: paused {entry['name']} ({reason}); it resumes when the machine cools")
                break
            if w["pid"] not in named:
                handed.append(dict(entry, why=f"{reason} — {no}"))
                log(state_dir, "hand-over", f"{entry['name']} ({w['kind']}): {reason} — {no}")
                tell("HIGH", f"handover:{entry['name']}", f"{host}: hand over {entry['name']} to a machine with room ({reason}; {no})")
            if call:
                break
    elif not why and clear:
        handed = []
        if paused:
            pick = paused.pop()
            resume(pick)
            log(state_dir, "resume", f"{pick['name']}: the readings fell back")
            tell("MEDIUM", f"resume:{pick['name']}", f"{host}: resumed {pick['name']}")

    handed = [h for h in handed if h["pid"] in live]
    save({"host": host, "updated": stamp(), "paused": paused, "hand_over": handed, "spared": spared})
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
