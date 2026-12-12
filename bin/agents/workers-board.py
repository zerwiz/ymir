#!/usr/bin/env python3
"""workers-board.py — the parallel-agents board: every agent pane and Eindri errand on this machine (plan 395 item 17).

    workers-board.py [--json]            the board as one JSON object (what /api/views/workers serves)
    workers-board.py --toon              the same, one row per worker, for a person at a terminal
    workers-board.py --since-hours N     how far back a finished errand stays on the board (default 48)

A reader, never a collector. It joins what the house already records:
  the live panes          bin/desktop/hlidskjalf-agents.sh (the /api/agents connector), and herdr's own pane list
                          for the agent's session file, from which the last tool call is read
  the errands             the errand ledger in the home's state: <id>.meta (launch) and <id>.status (claims)
  the branch              git, in the errand's worktree when it still exists
  the PR                  the newest pull request URL or #number the errand's claims name
A value whose source could not be read is the string "unmeasured"; a value that does not exist (no pane, no PR
yet) is null. Never a zero for an unread number. The shape is written in docs/features/the-fleet-views.md.

Test hooks: YMIR_WORKERS_AGENTS_JSON (connector output), YMIR_WORKERS_PANES_JSON (herdr pane list), YMIR_STATE_DIR,
YMIR_HOST, YMIR_WORKERS_NOW (epoch seconds).
"""
# card:
#   id: workers-board
#   does: the parallel-agents board: every agent pane and Eindri errand on this machine, with status, task, last tool, worktree, branch and PR
#   when: workers board; which agents are running; parallel agents; errands per project; what is each worker doing
#   run: python3 bin/agents/workers-board.py --json
#   effect: read
#   test: bin/agents/tests/test_workers_board.sh
#   outputs: JSON {view, version, machine, counts, groups, workers[]} (docs/features/the-fleet-views.md)
#   reason: /api/agents is roster-first and carries no branch, PR, tool or finished errand; this joins it with the errand ledger for one board per machine and project
# end card
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
    print(__doc__.strip())
    sys.exit(0)

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
UNMEASURED = "unmeasured"
PANE_RE = re.compile(r"^w[0-9A-Za-z]+:p[0-9A-Za-z]+$")
PR_URL = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/pull/(\d+)")
PR_NUM = re.compile(r"(?:PR\s*#|pull/)(\d+)\b")
LIVE_PANE = {"working", "blocked", "idle"}
OPEN_ERRAND = {"working", "blocked", "queued", "launched", "waiting", "started", "review"}


def arg(name, default=None):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def read(path, limit=None):
    try:
        with open(path, errors="replace") as fh:
            return fh.read(limit) if limit else fh.read()
    except OSError:
        return ""


def iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts)) if ts else None


def state_dir():
    if os.environ.get("YMIR_STATE_DIR"):
        return os.environ["YMIR_STATE_DIR"]
    r = subprocess.run(["bash", "-c", '. "$1/bin/vault/hoard-lib.sh" && hoard_state_dir S && printf %s "$S"', "_", ROOT],
                       capture_output=True, text=True, timeout=10)
    return r.stdout.strip()


def herdr_bin():
    """Resolved, never assumed on PATH: the gate's unit runs with a trimmed PATH (test_doors_fleet_path.sh)."""
    for c in (os.environ.get("HERDR_BIN_PATH"), shutil.which("herdr"), os.path.expanduser("~/.local/bin/herdr"),
              os.path.expanduser("~/.cargo/bin/herdr"), "/usr/local/bin/herdr", "/usr/bin/herdr"):
        if c and os.access(c, os.X_OK):
            return c
    return ""


def load_json_source(env, argv, timeout=8):
    """(data, how): a fixture file when the test names one, else the live command."""
    if os.environ.get(env):
        if not os.path.exists(os.environ[env]):
            return None, "no answer"
        try:
            return json.loads(read(os.environ[env])), "read"
        except ValueError:
            return None, "no answer"
    if not argv:
        return None, "absent"
    try:
        out = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, cwd=ROOT).stdout
        return json.loads(out), "read"
    except (subprocess.SubprocessError, ValueError, OSError):
        return None, "no answer"


def connector_rows():
    data, how = load_json_source("YMIR_WORKERS_AGENTS_JSON", ["bash", os.path.join(ROOT, "bin/desktop/hlidskjalf-agents.sh")])
    return (data if isinstance(data, list) else []), how


def herdr_panes():
    h = herdr_bin()
    data, how = load_json_source("YMIR_WORKERS_PANES_JSON", [h, "pane", "list"] if h else None)
    if not isinstance(data, dict):
        return {}, how
    panes = (data.get("result") or {}).get("panes") or data.get("panes") or []
    return {p.get("pane_id", ""): p for p in panes if p.get("pane_id")}, how


def last_tool(pane):
    """The last tool call in the agent's own session file: (name, at). Claude names it tool_use, pi toolCall."""
    s = (pane or {}).get("agent_session") or {}
    path = ""
    if s.get("kind") == "path":
        path = s.get("value") or ""
    elif s.get("kind") == "id" and re.match(r"^[0-9a-f-]{8,}$", s.get("value") or ""):
        hits = glob.glob(os.path.expanduser("~/.claude/projects/*/%s.jsonl" % s["value"]))
        path = hits[0] if hits else ""
    if not path or not os.path.exists(path):
        return UNMEASURED, None
    try:
        with open(path, "rb") as fh:
            fh.seek(max(0, os.path.getsize(path) - 262144))
            tail = fh.read().decode("utf-8", "replace")
    except OSError:
        return UNMEASURED, None
    names = re.findall(r'"type":\s*"(?:tool_use|toolCall)"\s*,\s*"id":\s*"[^"]*"\s*,\s*"name":\s*"([^"]+)"', tail)
    return (names[-1] if names else None), iso(int(os.path.getmtime(path)))


_git_cache = {}


def git(path, *args):
    key = (path,) + args
    if key not in _git_cache:
        try:
            r = subprocess.run(["git", "-C", path] + list(args), capture_output=True, text=True, timeout=5)
            _git_cache[key] = r.stdout.strip() if r.returncode == 0 else ""
        except (subprocess.SubprocessError, OSError):
            _git_cache[key] = ""
    return _git_cache[key]


def project_of(path):
    """The project is the repository the work sits in: its origin's name, else its folder's. A reaped worktree
    still names its repository: the folder in front of /.yggdrasil/."""
    if path and "/.yggdrasil/" in path and not os.path.isdir(path):
        path = path.split("/.yggdrasil/")[0]
    if not path or not os.path.isdir(path):
        return UNMEASURED
    url = git(path, "remote", "get-url", "origin")
    if url:
        return re.sub(r"\.git$", "", url.rstrip("/").split("/")[-1].split(":")[-1])
    top = git(path, "rev-parse", "--show-toplevel")
    return os.path.basename(top or path.rstrip("/"))


def brief_task(meta):
    """The errand's task: the first line of its brief (else its prompt) that says something — not the worker's
    standing preamble and not a bare section word."""
    for key in ("brief", "prompt"):
        for line in read(meta.get(key, ""), 6000).splitlines():
            s = line.strip().lstrip("#").strip().strip("*").strip()
            if not s or s.startswith(("---", "<!--")) or s.lower().startswith("you are ") \
                    or s.lower() in ("task", "brief", "errand", "the task"):
                continue
            return s[:160], key
    return None, None


def id_words(ident):
    """With no brief on record, the errand's id is the dispatch's own words: its slug, without the hash."""
    return re.sub(r"-[0-9a-f]{8}(-\d+)?(-review)?$", r"\2", ident or "").replace("-", " ").strip() or None


def errand_pr(claims):
    for line in reversed(claims):
        m = PR_URL.search(line)
        if m:
            return {"number": int(m.group(2)), "repo": m.group(1), "url": m.group(0)}
        m = PR_NUM.search(line)
        if m:
            return {"number": int(m.group(1)), "repo": None, "url": None}
    return None


def errands(sd, since, now):
    out = []
    for meta_path in glob.glob(os.path.join(sd, "*.meta")):
        kv = {}
        for line in read(meta_path).splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                kv[k.strip()] = v.strip()
        ident = kv.get("id") or os.path.basename(meta_path)[:-5]
        claims = [ln for ln in read(os.path.join(sd, ident + ".status")).splitlines() if ln.strip()]
        last = claims[-1] if claims else ""
        word = last.split(":", 1)[0].strip().lower() if last else (kv.get("state") or "").lower()
        try:
            launched = int(kv.get("launched") or 0)
        except ValueError:
            launched = 0
        if not launched:
            launched = int(os.path.getmtime(meta_path))
        out.append({"id": ident, "meta": kv, "claims": claims, "claim": last or None, "status": word or UNMEASURED,
                    "launched": launched, "pane": (kv.get("herdr_pane_id") or kv.get("window") or "").strip()})
    return out


def main():
    mode = "toon" if "--toon" in sys.argv else "json"
    try:
        since_h = float(arg("--since-hours", "48"))
    except ValueError:
        since_h = 48.0
    now = int(os.environ.get("YMIR_WORKERS_NOW") or time.time())
    machine = os.environ.get("YMIR_HOST") or os.uname().nodename.split(".")[0].lower()
    sd = state_dir()
    rows_c, how_c = connector_rows()
    panes, how_h = herdr_panes()
    live = [r for r in rows_c if r.get("pane") and (r.get("alive") or r.get("state") not in (None, "", "unseated", "unknown"))]
    by_pane = {r["pane"]: r for r in live}
    ers = errands(sd, since_h, now) if sd else []
    by_id = {e["id"]: e for e in ers}

    workers, seen = [], set()

    def worker(kind, e=None, c=None):
        meta = (e or {}).get("meta", {})
        pane_id = (c or {}).get("pane") or ((e or {}).get("pane") if (e or {}).get("pane") in panes else None)
        hp = panes.get(pane_id) if pane_id else None
        pane_state = (c or {}).get("state") or ((hp or {}).get("agent_status") if hp else None)
        if pane_id and not hp and not c:
            pane_state = "gone"
        elif hp and not hp.get("agent") and not c:
            pane_state = "shell"  # the pane stands, the agent in it has exited
        wt = meta.get("worktree") or None
        wt_exists = bool(wt) and os.path.isdir(wt)
        cwd = (c or {}).get("cwd") or ""
        where = wt if wt_exists else (meta.get("project") or cwd)
        branch = None
        if wt_exists:
            branch = git(wt, "branch", "--show-current") or UNMEASURED
        elif cwd and os.path.isdir(cwd) and kind == "pane":
            branch = git(cwd, "branch", "--show-current") or None
        task, task_from = brief_task(meta) if e else (None, None)
        if not task and e:
            task, task_from = id_words(e["id"]), "id"
        tool, tool_at = (last_tool(hp) if hp and hp.get("agent") else (None, None))
        if pane_id and how_h != "read":
            tool, tool_at = UNMEASURED, None
        return {
            "kind": kind,
            "id": (e or {}).get("id") or ("pane:" + pane_id if pane_id else None),
            "machine": machine,
            "project": project_of(where or wt) if (where or wt) else UNMEASURED,
            "project_path": meta.get("project") or (git(cwd, "rev-parse", "--show-toplevel") if cwd and os.path.isdir(cwd) else None) or None,
            "pane": pane_id,
            "pane_state": pane_state,
            "harness": meta.get("harness") or (c or {}).get("harness") or (hp or {}).get("agent") or UNMEASURED,
            "model": meta.get("model") or (c or {}).get("model") or None,
            "role": meta.get("role") or meta.get("kind") or None,
            "status": (e or {}).get("status") or pane_state or UNMEASURED,
            "claim": (e or {}).get("claim"),
            "task": task,
            "task_from": task_from,
            "tool": tool,
            "tool_at": tool_at,
            "worktree": wt or (cwd if kind == "pane" and "/.yggdrasil/" in cwd else None),
            "worktree_exists": wt_exists if wt else None,
            "branch": branch,
            "pr": errand_pr((e or {}).get("claims") or []),
            "launched_at": iso((e or {}).get("launched")),
        }

    # Every errand a live pane holds, then every errand still open or recent, then the panes no errand claims.
    for c in live:
        e = by_id.get(c.get("errand") or "")
        if e:
            seen.add(e["id"])
        workers.append(worker("errand" if e else "pane", e, c))
    cut = now - since_h * 3600
    for e in sorted(ers, key=lambda x: -x["launched"]):
        if e["id"] in seen:
            continue
        if e["status"] in OPEN_ERRAND or e["launched"] >= cut:
            seen.add(e["id"])
            workers.append(worker("errand", e, by_pane.get(e["pane"])))

    groups = {}
    for w in workers:
        groups.setdefault((w["machine"], w["project"]), []).append(w["id"])
    count = lambda pred: sum(1 for w in workers if pred(w))
    board = {
        "view": "workers",
        "version": 1,
        "machine": machine,
        "measured_at": iso(now),
        "since_hours": since_h,
        "sources": {"connector": how_c, "herdr": how_h, "errands": "read" if sd else UNMEASURED},
        "counts": {
            "workers": len(workers),
            "live_panes": count(lambda w: w["pane_state"] in LIVE_PANE),
            "working": count(lambda w: w["pane_state"] == "working"),
            "blocked": count(lambda w: w["pane_state"] == "blocked"),
            "open_errands": count(lambda w: w["kind"] == "errand" and w["status"] in OPEN_ERRAND),
            "with_pr": count(lambda w: w["pr"]),
        },
        "groups": [{"machine": m, "project": p, "ids": ids} for (m, p), ids in sorted(groups.items())],
        "workers": workers,
    }
    if mode == "json":
        print(json.dumps(board, ensure_ascii=False))
        return 0
    q = lambda s: json.dumps("" if s is None else str(s), ensure_ascii=False)
    print("workers[%d]{machine,project,id,pane,pane_state,status,tool,branch,pr}:" % len(workers))
    for w in workers:
        pr = "#%d" % w["pr"]["number"] if w["pr"] else ""
        print("  " + ",".join(q(x) for x in (w["machine"], w["project"], w["id"], w["pane"], w["pane_state"], w["status"], w["tool"], w["branch"], pr)))
    print("live panes: %d · open errands: %d · herdr: %s" % (board["counts"]["live_panes"], board["counts"]["open_errands"], how_h))
    return 0


if __name__ == "__main__":
    sys.exit(main())
