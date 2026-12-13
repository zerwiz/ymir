#!/usr/bin/env python3
"""tell_all.py — one line to every agent in the fleet, or every agent on one machine (plan 419 part 7).

Called by bin/fleet/tell-all.sh with the home and the runtime root. Every agent is reached by a road that already
exists, and every one is reported, delivered or not (nothing is refused silently):

  a herdr pane       bin/agents/eindri-send.sh [--from <who>] [<machine>:]<pane> "<line>"   (stamped, noted for reply)
  a Cloudroom thread room-cli thread tell <id> "<line>"   (the threads are read from each machine's room measurement)
  a machine whose    bin/fleet/arm-send.sh <machine> "<line>"   (its arm holder is asked to carry it)
  panes cannot be
  listed
"""
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys

# --help is answered before anything runs, by every entry script (bin/gates/help-line.py)
if __name__ == "__main__" and sys.argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

VERBS = {
    "stop": ("STOP (fleet control): finish the step you are on, commit your work on your own branch, write where you "
             "stopped on the board (bin/agents/claim.sh report <your task key> --progress \"stopped: <where>\"), and "
             "start nothing new."),
    "pause": ("PAUSE (fleet control): this machine needs room. Stop at the next safe point, start no build, test run "
              "or new agent, and wait until you are told RESUME. Say so on the board: bin/agents/claim.sh report "
              "<your task key> --waiting \"paused by fleet control\"."),
    "resume": ("RESUME (fleet control): you may go on with your task. Clear your wait on the board: "
               "bin/agents/claim.sh report <your task key> --waiting \"\"."),
    "report": ("REPORT (fleet control): write where you are on the fleet board now: bin/agents/claim.sh report <your "
               "task key> --progress \"<what is done, what is next>\" [--pct N] [--waiting \"<what you wait for>\"] "
               "[--pr <url>]. No task claimed yet? Claim it first: bin/agents/claim.sh take task:<slug> --field "
               "task=\"<the task in words>\"."),
}


def run(cmd, timeout, env=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env)
        return r.returncode, (r.stdout + r.stderr).strip()
    except subprocess.TimeoutExpired:
        return 124, f"no answer in {timeout}s"
    except OSError as e:
        return 127, str(e)


def last(s, n=160):
    lines = [x for x in (s or "").splitlines() if x.strip()]
    return (lines[-1] if lines else "")[:n]


def panes_of(root, host, me, road):
    """→ (list of pane ids, error)."""
    if os.environ.get("TELL_ALL_PANES_FIXTURE"):  # tests: {"host": ["w1:p1", …]} or {"host": "error text"}
        doc = json.load(open(os.environ["TELL_ALL_PANES_FIXTURE"]))
        v = doc.get(host)
        return (v, None) if isinstance(v, list) else ([], v or "no herdr answer")
    if host == me:
        rc, out = run([sys.executable, "-I", os.path.join(root, "bin/seat/herdr-agents.py"), "--tsv"], 15)
    else:
        if not road:
            return [], "no road in the registry"
        far = ("d=${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}; [ -f $d/bin/seat/herdr-agents.py ] || d=$HOME/ymir; "
               "python3 $d/bin/seat/herdr-agents.py --tsv")
        rc, out = run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", road, f"bash -lc '{far}'"], 20)
    if rc != 0:
        return [], f"herdr did not answer ({last(out) or 'exit %d' % rc})"
    panes = [ln.split("\t")[0] for ln in out.splitlines() if "\t" in ln]
    return panes, None


def main(argv):
    home, root = argv[0], argv[1]
    args = argv[2:]
    machine, sender, dry, js = None, None, False, False
    rest = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--machine":
            machine = args[i + 1] if i + 1 < len(args) else ""
            i += 2
        elif a == "--from":
            sender = args[i + 1] if i + 1 < len(args) else ""
            i += 2
        elif a == "--dry-run":
            dry, i = True, i + 1
        elif a == "--json":
            js, i = True, i + 1
        else:
            rest.append(a)
            i += 1
    if not rest:
        print("tell-all: give a verb: stop | pause | resume | report | say \"<text>\"", file=sys.stderr)
        return 2
    verb = rest[0]
    if verb == "say":
        text = " ".join(rest[1:]).strip()
        if not text:
            print("tell-all: say needs the words to send", file=sys.stderr)
            return 2
    elif verb in VERBS:
        text = VERBS[verb] + ((" " + " ".join(rest[1:])) if rest[1:] else "")
    else:
        print(f"tell-all: unknown verb {verb} (stop | pause | resume | report | say)", file=sys.stderr)
        return 2

    sys.path.insert(0, os.path.join(root, "bin", "fleet"))
    import room  # noqa: E402 — the one reader of the fleet and its roads

    me = room.this_host()
    hosts = room.registry(home)
    doc = room.fleet(home)
    cards = {c["host"]: c for c in doc["machines"]}
    names = sorted(cards)
    if machine:
        if machine not in cards:
            print(f"tell-all: {machine} is not a fleet machine (the fleet: {', '.join(names)})", file=sys.stderr)
            return 2
        names = [machine]
    self_thread = os.environ.get("ROOM_THREAD_ID", "")
    self_pane = os.environ.get("HERDR_PANE_ID", "")

    targets = []  # each: machine, kind, target, road, cmd | None, detail
    for h in names:
        row = hosts.get(h) or {}
        road = room.road_of(row) if h != me else None
        panes, perr = panes_of(root, h, me, road)
        for p in panes:
            if h == me and p == self_pane:
                continue
            tgt = p if h == me else f"{h}:{p}"
            cmd = ["bash", os.path.join(root, "bin/agents/eindri-send.sh")]
            if sender:
                cmd += ["--from", sender]
            targets.append({"machine": h, "kind": "herdr", "target": tgt, "road": "eindri-send", "cmd": cmd + [tgt, text]})
        if perr:
            cmd = ["bash", os.path.join(root, "bin/fleet/arm-send.sh"), h, f"[to every agent on {h}] {text}"]
            targets.append({"machine": h, "kind": "arm", "target": f"the arm holder on {h}", "road": "arm-send",
                            "cmd": cmd, "why": f"its panes could not be listed: {perr}; the holder is asked to carry it"})
        card = cards[h]
        if not card.get("reachable"):
            targets.append({"machine": h, "kind": "machine", "target": h, "road": "none", "cmd": None,
                            "why": f"the machine did not answer ({card.get('error')}); its Cloudroom threads are unknown"})
            continue
        for a in (card.get("agents") or {}).get("list") or []:
            if a.get("kind") != "cloudroom" or not a.get("thread") or a["thread"] == self_thread:
                continue
            if any(t["kind"] == "cloudroom" and t["target"] == a["thread"] for t in targets):
                continue
            rc_cli = os.environ.get("ROOM_CLI") or shutil.which("room-cli")
            line = text if not sender else f"[from {sender}] {text}"
            targets.append({"machine": h, "kind": "cloudroom", "target": a["thread"], "road": "room-cli thread tell",
                            "cmd": [rc_cli, "thread", "tell", a["thread"], line] if rc_cli else None,
                            "why": None if rc_cli else "room-cli is not on this machine; the thread was not told"})

    def send(t):
        if dry:
            return dict(t, result="would send" if t["cmd"] else "not sent", detail=t.get("why") or "dry run")
        if not t["cmd"]:
            return dict(t, result="not sent", detail=t.get("why"))
        env = dict(os.environ, EINDRI_SEND_WAIT=os.environ.get("TELL_ALL_WAIT", "3"))
        rc, out = run(t["cmd"], int(os.environ.get("TELL_ALL_TIMEOUT", "60")), env)
        if t["kind"] == "arm":
            ok = rc == 0
            return dict(t, result="handed" if ok else "failed", detail=t.get("why") if ok else last(out))
        return dict(t, result="sent" if rc == 0 else "failed", detail=last(out) if rc else None)

    with concurrent.futures.ThreadPoolExecutor(max_workers=int(os.environ.get("TELL_ALL_PARALLEL", "8"))) as ex:
        results = list(ex.map(send, targets))
    for r in results:
        r.pop("cmd", None)
        r.pop("why", None)

    if js:
        print(json.dumps({"verb": verb, "text": text, "from": sender, "machine": machine, "dry_run": dry,
                          "targets": results}))
    else:
        print(f"tell[{len(results)}]{{machine,kind,target,road,result,detail}}:")
        for r in results:
            print("  " + ",".join(room.q(r.get(k)) for k in ("machine", "kind", "target", "road", "result", "detail")))
        if not results:
            print("  # no agent was found to tell")
    bad = [r for r in results if r["result"] in ("failed", "not sent")]
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
