#!/usr/bin/env python3
"""errand-procs.py — the processes an errand's worker left running in its worktree, listed or stopped.

WHY (2026-12-03). A worker starts test daemons, dev servers, replays, browsers and MCP servers, and when its
seat closed nothing stopped them: on a dev box they kept burning CPU for days after their terminals were gone.
seat-reap.sh calls this when it closes a seat, so a finished errand leaves nothing running behind it.

WHAT IS THE WORKER'S (all three must hold, so nothing of the operator's is touched):
  · same user, and its working directory is the worktree or under it
  · it started AFTER the worktree was born (the worktree's `.git` entry): older than the errand, not the errand's
  · it is not an editor, a terminal or a file manager (a window the operator may hold open there)
The caller and its ancestors are never in the list.

    errand-procs.py list <worktree>              who would be stopped, and why (nothing is sent)
    errand-procs.py stop <worktree> [--grace N]  TERM each, wait N s (default 5), KILL what is left

THE WORKER'S SCOPE (plan 421, 2026-12-13). The worktree test misses what does not sit in the worktree: a test hall's
Hermes gateways (their home under a scratch folder) and a headless browser outlived their worker, reparented to
systemd. The Eindri road now starts each worker in its own cgroup scope (bin/seat/agent-scope.sh --ceiling --errand),
and a cgroup is not escaped by setsid or reparenting. Each scope has a record (unit, errand, lead pid, pane):

    errand-procs.py tree <pid>                          the pid and its descendants, one per line
    errand-procs.py scopes list                         every recorded scope: its errand, lead, processes, verdict
    errand-procs.py scopes reap [--idle-secs N] [--agents FILE] [--status-dir D]... [--grace N] [--dry]
        ENDED  the lead is gone            -> every process left in the scope is stopped
        IDLE   the lead lives, its pane is not `working`, and nothing was reported for N s (default
               YMIR_REAP_IDLE_SECS or 1800: the newest of the scope's start, its errand's `<id>.status` in a
               --status-dir, and the last sweep that saw it working) -> what it started is stopped, never the
               agent: every browser in the scope, its shell children and what they run (background test servers),
               and whatever left its process tree (daemons, test gateways). The harness and its tool servers stay.
        the worker's processes are its scope's AND those that left it (Chromium asks the user manager for a scope of
        its own): descendants by parent pid, processes whose environment names the scope (YMIR_CEILING_SCOPE), orphans
        and browsers in the worker's worktree started after it (the record's cwd), and escapees remembered by pid and
        start time at an earlier sweep. A record with nothing left is removed.
    errand-procs.py scopes stop <errand> [--grace N]    the seat closed: every process in that errand's scopes

Containers are not processes of the worktree: a worker's container carries its label (the container law).
Test seams: ERRAND_PROCS_ROOT (a fake /proc is NOT supported for stop; the test uses its own real sleeps),
YMIR_AGENT_SCOPE_RECORDS (the records), ERRAND_PROCS_CGROUP_ROOT (default /sys/fs/cgroup).
Exit: 0 done (or nothing to stop) · 2 usage.
"""
# card:
#   id: errand-procs
#   does: list or stop what an errand's worker left running in its worktree when the seat closes
#   when: a closed errand left daemons running; list or stop what its worker started in the worktree
#   run: bin/seat/errand-procs.py list <worktree>
#   effect: read, write
#   test: bin/seat/tests/test_errand_procs.sh
#   reason: seat-reap closes the pane and the workspace; nothing stopped the daemons a worker had started
# end card
from __future__ import annotations

import os
import signal
import sys
import time

NEVER = {"zed", "zed-editor", "code", "codium", "cursor", "nvim", "vim", "emacs", "helix", "hx", "kate",
         "alacritty", "kitty", "foot", "ghostty", "wezterm", "wezterm-gui", "gnome-terminal", "konsole",
         "nautilus", "thunar", "dolphin", "herdr", "tmux", "zellij"}


def ancestors() -> set[int]:
    out, pid = set(), os.getpid()
    while pid > 1:
        out.add(pid)
        try:
            stat = open(f"/proc/{pid}/stat").read()
            pid = int(stat[stat.rfind(")") + 2:].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def boot_time() -> float:
    for line in open("/proc/stat"):
        if line.startswith("btime "):
            return float(line.split()[1])
    return 0.0


def candidates(worktree: str) -> list[dict]:
    wt = os.path.realpath(worktree)
    git = os.path.join(wt, ".git")
    if not os.path.lexists(git):
        return []
    born = os.lstat(git).st_mtime
    hz = os.sysconf("SC_CLK_TCK")
    btime = boot_time()
    me, uid, skip = os.getpid(), os.getuid(), ancestors()
    out = []
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        pid = int(name)
        if pid in skip or pid == me:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != uid:
                continue
            cwd = os.path.realpath(os.readlink(f"/proc/{pid}/cwd"))
            stat = open(f"/proc/{pid}/stat").read()
            comm = stat[stat.find("(") + 1:stat.rfind(")")]
            started = btime + int(stat[stat.rfind(")") + 2:].split()[19]) / hz
            cmd = open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\0", b" ").decode(errors="replace").strip()
        except (OSError, ValueError, IndexError):
            continue
        if not (cwd == wt or cwd.startswith(wt + os.sep)):
            continue
        if started < born or comm in NEVER:
            continue
        out.append({"pid": pid, "comm": comm, "cmd": cmd[:140], "age": int(time.time() - started)})
    return out


def alive(pid: int) -> bool:
    """Running, not merely a zombie waiting for a parent that never reaps it (it holds no CPU, port or memory)."""
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    try:
        st = open(f"/proc/{pid}/stat").read()
        return st[st.rfind(")") + 2:].split()[0] != "Z"
    except (OSError, IndexError):
        return True


def terminate(pids: list[int], grace: float, say) -> None:
    """TERM each, wait up to `grace`, KILL what is left; `say(pid, how)` names each one."""
    for p in pids:
        try:
            os.kill(p, signal.SIGTERM)
            say(p, "term")
        except OSError:
            pass
    end = time.time() + grace
    while time.time() < end and any(alive(p) for p in pids):
        time.sleep(0.2)
    for p in pids:
        if alive(p):
            try:
                os.kill(p, signal.SIGKILL)
                say(p, "kill")
            except OSError:
                pass


# ── the worker's scope (plan 421) ───────────────────────────────────────────────────────────────────────────
# The processes that stand between a scope's lead and the harness: the launch line's own wrappers.
WRAPPERS = {"nice", "env", "bash", "sh", "dash", "zsh", "systemd-run", "timeout", "ionice", "setsid",
            "agent-scope.sh", "taskpolicy"}


def proc_table() -> tuple[dict[int, int], dict[int, str]]:
    ppid, comm = {}, {}
    for e in os.listdir("/proc"):
        if not e.isdigit():
            continue
        try:
            st = open(f"/proc/{e}/stat").read()
            ppid[int(e)] = int(st[st.rfind(")") + 2:].split()[1])
            comm[int(e)] = st[st.find("(") + 1:st.rfind(")")]
        except (OSError, ValueError, IndexError):
            continue
    return ppid, comm


def children(ppid: dict[int, int]) -> dict[int, list[int]]:
    kids: dict[int, list[int]] = {}
    for p, pp in ppid.items():
        kids.setdefault(pp, []).append(p)
    return kids


def tree(pid: int) -> list[int]:
    kids = children(proc_table()[0])
    out, pending = [], [pid]
    while pending:
        p = pending.pop()
        out.append(p)
        pending.extend(kids.get(p, []))
    return out


def records_dir() -> str:
    return os.environ.get("YMIR_AGENT_SCOPE_RECORDS") or os.path.join(
        os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "ymir", "agent-scopes")


def read_records() -> list[dict]:
    d, out = records_dir(), []
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return []
    for n in names:
        if not n.endswith(".scope"):
            continue
        rec = {"path": os.path.join(d, n)}
        try:
            for line in open(rec["path"]):
                k, _, v = line.rstrip("\n").partition("=")
                rec[k] = v
            rec["seen"] = os.stat(rec["path"]).st_mtime
        except OSError:
            continue
        rec.setdefault("unit", n)
        out.append(rec)
    return out


def cgroup_of(pid: int) -> str:
    try:
        for line in open(f"/proc/{pid}/cgroup"):
            if line.startswith("0::"):
                return line[3:].strip()
    except OSError:
        pass
    return ""


def cgroup_dir(unit: str, lead: int) -> str:
    root = os.environ.get("ERRAND_PROCS_CGROUP_ROOT", "/sys/fs/cgroup")
    rel = cgroup_of(lead) if lead else ""
    if rel.endswith("/" + unit):
        return root + rel
    uid = os.getuid()
    base = f"{root}/user.slice/user-{uid}.slice/user@{uid}.service"
    for slice_ in ("app.slice", "", "session.slice", "background.slice"):
        d = os.path.join(base, slice_, unit) if slice_ else os.path.join(base, unit)
        if os.path.isdir(d):
            return d
    return ""


def scope_pids(d: str) -> list[int]:
    out = []
    for dirpath, _dirs, _files in os.walk(d):
        try:
            out.extend(int(x) for x in open(os.path.join(dirpath, "cgroup.procs")).read().split())
        except (OSError, ValueError):
            continue
    return out


def lead_alive(rec: dict) -> int:
    """The lead pid when it still runs AND still stands in this scope (a reused pid is not the lead)."""
    try:
        lead = int(rec.get("lead") or 0)
    except ValueError:
        return 0
    if lead <= 0 or not alive(lead):
        return 0
    return lead if cgroup_of(lead).endswith("/" + rec["unit"]) else 0


SHELLS = {"bash", "sh", "dash", "zsh", "fish"}
BROWSER_MARKS = ("chrome", "chromium", "headless_shell", "firefox", "msedge")


def is_browser(pid: int, comm: str) -> bool:
    try:
        exe = os.path.basename(os.readlink(f"/proc/{pid}/exe")).lower()
    except OSError:
        exe = ""
    return any(m in comm.lower() or m in exe for m in BROWSER_MARKS)


def idle_victims(lead: int, members: set[int]) -> set[int]:
    """What an idle worker started, never the agent itself.

    The agent is the lead and the wrappers down to the harness. Stopped: (a) whatever left the harness's tree (a daemon
    reparented to systemd: a test gateway), (b) every browser in the scope, (c) the harness's shell children and what
    they started (its tool commands: an idle agent runs none, so these are background test servers). Kept: the
    harness's other children and their non-browser descendants (its tool servers, e.g. an MCP server behind npm exec).
    """
    ppid, comm = proc_table()
    kids = children(ppid)
    chain, node = {lead}, lead
    while comm.get(node, "") in WRAPPERS:
        mine = [k for k in kids.get(node, []) if k in members]
        if len(mine) != 1:
            break
        node = mine[0]
        chain.add(node)

    def subtree(p: int) -> set[int]:
        out, pending = set(), [p]
        while pending:
            q = pending.pop()
            out.add(q)
            pending.extend(kids.get(q, []))
        return out & members

    victims = members - subtree(node) - chain                                   # (a)
    victims |= {p for p in members if is_browser(p, comm.get(p, ""))}           # (b)
    for k in kids.get(node, []):
        if k in members and comm.get(k, "") in SHELLS:
            victims |= subtree(k)                                               # (c)
    return victims - chain


# A pane herdr LISTED with one of these is positively not working, and only then may the idle clock run (#1140 judge,
# round 1). A pane herdr does not list (a tmux seat, an agent-run with no pane), a record with no pane, or an agents
# file that is missing, empty or unreadable is UNKNOWN, and an unknown worker is treated as working: untouched.
NOT_WORKING = ("idle", "done")


def pane_status(agents_file: str) -> dict[str, str] | None:
    """{pane: status} from herdr's agent list, or None when the list could not be read (status unknown)."""
    if not agents_file:
        return None
    try:
        import json
        rows = json.load(open(agents_file))
        if not isinstance(rows, list):
            return None
        return {a.get("pane_id") or "": a.get("agent_status") or "" for a in rows if isinstance(a, dict)}
    except Exception:
        return None


def last_report(rec: dict, status_dirs: list[str]) -> float:
    newest = max(float(rec.get("started") or 0), float(rec.get("seen") or 0))
    errand = rec.get("errand") or ""
    for d in status_dirs:
        try:
            newest = max(newest, os.stat(os.path.join(d, f"{errand}.status")).st_mtime)
        except OSError:
            continue
    return newest


def opt(argv: list[str], flag: str, default: str = "") -> str:
    return argv[argv.index(flag) + 1] if flag in argv and argv.index(flag) + 1 < len(argv) else default


def start_of(pid: int) -> str:
    try:
        st = open(f"/proc/{pid}/stat").read()
        return st[st.rfind(")") + 2:].split()[19]
    except (OSError, IndexError):
        return ""


def worker_procs(rec: dict, members: set[int], me: set[int]) -> set[int]:
    """The worker's processes, including those that LEFT its cgroup.

    A cgroup is not escaped by setsid, but it is by asking the user manager for a scope of one's own, which Chromium
    does for itself (components/dbus/xdg/systemd.cc: app-org.chromium.Chromium-<pid>.scope). Three links survive it:
    a descendant of a member (by parent pid, in any cgroup); a process of this user whose environment names this
    scope (YMIR_CEILING_SCOPE, inherited from the worker on every wrapped road); an orphan or a browser whose working
    directory is the worker's git worktree and that started after it (the rule `stop <worktree>` already trusts,
    narrowed); and an escapee remembered by pid and start time at an earlier sweep (<record>.escaped).
    """
    unit, uid = rec["unit"], os.getuid()
    ppid, _comm = proc_table()
    kids = children(ppid)
    out, pending = set(members), list(members)
    while pending:
        for k in kids.get(pending.pop(), []):
            if k not in out:
                out.add(k)
                pending.append(k)
    mark = b"YMIR_CEILING_SCOPE=" + unit.encode()
    for pid in ppid:
        if pid in out:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != uid:
                continue
            if mark in open(f"/proc/{pid}/environ", "rb").read().split(b"\0"):
                out.add(pid)
        except OSError:
            continue
    # the worktree link: an ORPHAN or a BROWSER of this user whose working directory is the worker's git worktree and
    # that started after the worker did (Chromium overwrites its environment block, but it keeps its cwd)
    # Only a LINKED worktree counts (its .git is a file): a primary checkout or the pin (a .git directory) is shared
    # by the operator and every session, and a process started there is never the worker's (#1140 judge, round 1).
    cwd = os.path.realpath(rec.get("cwd") or "/")
    if cwd not in ("/", os.path.realpath(os.path.expanduser("~"))) and os.path.isfile(os.path.join(cwd, ".git")):
        born = float(rec.get("started") or 0) - 1
        hz, btime = os.sysconf("SC_CLK_TCK"), boot_time()
        for pid, pp in ppid.items():
            if pid in out:
                continue
            c = _comm.get(pid, "")
            if c in NEVER or not (is_browser(pid, c) or pp == 1 or _comm.get(pp, "") == "systemd"):
                continue
            try:
                if os.stat(f"/proc/{pid}").st_uid != uid:
                    continue
                pcwd = os.path.realpath(os.readlink(f"/proc/{pid}/cwd"))
                started = btime + int(start_of(pid) or 0) / hz
            except (OSError, ValueError):
                continue
            if (pcwd == cwd or pcwd.startswith(cwd + os.sep)) and started >= born:
                out.add(pid)
    try:
        for item in open(rec["path"] + ".escaped").read().split():
            pid_s, _, start = item.partition(":")
            if pid_s.isdigit() and int(pid_s) not in out and start and start_of(int(pid_s)) == start:
                out.add(int(pid_s))
    except OSError:
        pass
    pending = list(out)   # and what the linked ones started (a browser's zygote and renderers)
    while pending:
        for k in kids.get(pending.pop(), []):
            if k not in out:
                out.add(k)
                pending.append(k)
    return {p for p in out if p not in me and alive(p)}


def remember_escaped(rec: dict, procs: set[int], members: set[int]) -> None:
    gone = sorted(procs - members)
    try:
        if gone:
            open(rec["path"] + ".escaped", "w").write(" ".join(f"{p}:{start_of(p)}" for p in gone) + "\n")
        elif os.path.exists(rec["path"] + ".escaped"):
            os.remove(rec["path"] + ".escaped")
    except OSError:
        pass


def forget(rec: dict) -> None:
    for f in (rec["path"], rec["path"] + ".escaped"):
        try:
            os.remove(f)
        except OSError:
            pass


def scopes(argv: list[str]) -> int:
    verb = argv[0] if argv else ""
    grace = float(opt(argv, "--grace", "5"))
    dry = "--dry" in argv or verb == "list"
    me = ancestors()

    def say(p, how):
        print(f"{'kill ' if how == 'kill' else 'stop '} pid {p}")

    def members_of(rec: dict, lead: int) -> set[int]:
        d = cgroup_dir(rec["unit"], lead)
        return set(p for p in scope_pids(d) if p not in me) if d else set()

    if verb == "stop":
        if len(argv) < 2:
            print("usage: errand-procs.py scopes stop <errand> [--grace N]", file=sys.stderr)
            return 2
        for rec in read_records():
            if rec.get("errand") != argv[1]:
                continue
            members = members_of(rec, lead_alive(rec))
            pids = sorted(worker_procs(rec, members, me))
            print(f"scope {rec['unit']} (errand {argv[1]}): {len(pids)} process(es) stopped — the seat closed")
            terminate(pids, grace, say)
            if not worker_procs(rec, members_of(rec, 0), me):
                forget(rec)
        return 0
    if verb not in ("list", "reap"):
        print("usage: errand-procs.py scopes list|reap|stop …", file=sys.stderr)
        return 2
    idle_secs = float(opt(argv, "--idle-secs", os.environ.get("YMIR_REAP_IDLE_SECS", "1800")))
    status_dirs = [argv[i + 1] for i, a in enumerate(argv[:-1]) if a == "--status-dir"]
    panes = pane_status(opt(argv, "--agents"))
    now = time.time()
    rows = []
    for rec in read_records():
        unit, lead = rec["unit"], lead_alive(rec)
        members = members_of(rec, lead)
        procs = worker_procs(rec, members, me)
        if not procs:
            rows.append((unit, rec.get("errand", ""), "gone", 0, "nothing of the worker runs — record removed"))
            if not dry:
                forget(rec)
            continue
        if not dry:
            remember_escaped(rec, procs, members)
        if not lead:
            victims, verdict, why = sorted(procs), "ended", "the worker is gone; what it left is stopped"
        else:
            pane = rec.get("pane") or ""
            st = panes.get(pane) if (panes is not None and pane) else None
            if st == "working":
                if not dry:
                    os.utime(rec["path"])   # the last sweep that saw it working counts as a report
                rows.append((unit, rec.get("errand", ""), "working", 0, "the agent is working — untouched"))
                continue
            if st not in NOT_WORKING:
                why = ("no pane is recorded" if not pane else "the agent list could not be read" if panes is None
                       else f"herdr does not list {pane}" if st is None else f"herdr says {st}")
                rows.append((unit, rec.get("errand", ""), "unknown", 0, f"{why} — not known idle, untouched"))
                continue
            quiet = now - last_report(rec, status_dirs)
            if quiet < idle_secs:
                rows.append((unit, rec.get("errand", ""), "live", 0, f"quiet {int(quiet)} s of {int(idle_secs)} s"))
                continue
            victims = sorted(idle_victims(lead, procs))
            verdict, why = "idle", f"idle {int(quiet)} s; the agent stays, what it started is stopped"
        rows.append((unit, rec.get("errand", ""), verdict, len(victims), why))
        if not dry and victims:
            terminate(victims, grace, say)
    print(f"scopes[{len(rows)}]{{unit,errand,verdict,stopped,why}}:")
    for r in rows:
        print('  "%s","%s","%s",%s,"%s"' % r)
    return 0


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0 if argv else 2
    if argv[0] == "tree" and len(argv) > 1 and argv[1].isdigit():
        print("\n".join(map(str, tree(int(argv[1])))))
        return 0
    if argv[0] == "scopes":
        return scopes(argv[1:])
    if argv[0] not in ("list", "stop") or len(argv) < 2:
        print("usage: errand-procs.py list|stop <worktree> [--grace N]", file=sys.stderr)
        return 2
    grace = 5.0
    if "--grace" in argv:
        grace = float(argv[argv.index("--grace") + 1])
    found = candidates(argv[1])
    for p in found:
        print(f"{'stop' if argv[0] == 'stop' else 'would stop'}  pid {p['pid']} ({p['cmd'] or p['comm']}), "
              f"running {p['age']} s in the worktree")
    if argv[0] == "list" or not found:
        if not found:
            print("nothing of the errand's is running in the worktree")
        return 0
    for p in found:
        try:
            os.kill(p["pid"], signal.SIGTERM)
        except OSError:
            pass
    end = time.time() + grace
    while time.time() < end and any(alive(p["pid"]) for p in found):
        time.sleep(0.2)
    for p in found:
        if alive(p["pid"]):
            try:
                os.kill(p["pid"], signal.SIGKILL)
                print(f"kill  pid {p['pid']} did not end on TERM within {grace:g} s")
            except OSError:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
