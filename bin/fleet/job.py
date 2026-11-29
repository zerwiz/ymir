#!/usr/bin/env python3
"""job.py — a job shared between machines, kept as pieces in the claims ledger (the engine of `job.sh`).

There is no job store. A piece is a claim (`job:<id>.<piece>`, bin/agents/claim.sh) that carries its job's fields,
so every seat reads it through the home and claim.sh stays its only writer. Receipts and wakes are the Veil's and
fleet-tell's. This file only reads the claims, checks artifacts, and calls those doors.

  job.sh new <id> --owner <seat> [--item <work item>] [--pace SECONDS]
             --piece <name>=<artifact> [--after <name>=<piece it needs>] …
  job.sh split <id> --seat <seat>=<weight> …          divide the pieces nobody holds; run again to re-balance
  job.sh claim <id> [<piece>] [--errand <id>]          take a piece (the next ready one assigned here)
  job.sh next <id>                                     what this seat can start now (its inputs checked HERE)
  job.sh report <id> <piece> --at <where>              the producer says where it is (nothing is done yet)
  job.sh done <id> <piece> [--at <where>]              the RECEIVER checks the artifact; only then it is done
  job.sh stalls [--pace SECONDS] [--tell]              what is stuck and why; --tell says it once
  job.sh show [<id>]                                   every job, every piece, holder and state

ARTIFACTS (checked on the machine that runs `done`):
  file:<path>                      the file exists here and is not empty
  marker:<path>::<text>            the text is in that file
  commit:<repo path>@<remote>/<branch>   with --at <sha>: the commit is on that remote branch after a fetch, and is
                                   not older than the job
  <path> may start with ~ or hold $VARIABLES, so each machine resolves its own.
"""
from __future__ import annotations

import calendar
import os
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NAME = re.compile(r"[A-Za-z0-9_-]+")
CLOCK_SLACK = 300  # seconds two machines' clocks may differ
DEFAULT_PACE = 3600


def door(env: str, rel: str) -> str:
    return os.environ.get(env) or str(ROOT / "bin" / rel)


def seat() -> str:
    return os.environ.get("YMIR_SEAT") or os.uname().nodename.split(".")[0]


def now() -> int:
    return int(os.environ.get("CLAIM_NOW") or time.time())


def epoch(iso: str) -> int:
    try:
        return calendar.timegm(time.strptime(iso, "%Y-%m-%dT%H:%M:%SZ"))
    except (ValueError, TypeError):
        return 0


def claims_dir() -> Path:
    r = subprocess.run(["bash", door("YMIR_JOB_HODD", "vault/hodd.sh"), "path"], capture_output=True, text=True)
    if r.returncode != 0 or not r.stdout.strip():
        raise SystemExit("job: no home (YMIR_HOME unresolved)")
    return Path(r.stdout.strip()).parent / "state" / "claims"


def claim(*args: str) -> tuple[int, str]:
    r = subprocess.run(["bash", door("YMIR_JOB_CLAIM", "agents/claim.sh"), *args], capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr).strip()


def sync() -> None:
    if os.environ.get("CLAIM_NO_SYNC") == "1":
        return
    r = subprocess.run(["bash", door("YMIR_JOB_SYNC", "vault/home-sync.sh"), "begin"], capture_output=True, text=True)
    if r.returncode != 0:
        print("job: the home could not be pulled — this is the LOCAL view", file=sys.stderr)


def jobs() -> dict[str, dict[str, dict]]:
    """job id -> piece -> the claim's fields."""
    out: dict[str, dict[str, dict]] = {}
    for f in sorted(claims_dir().glob("job_*/coder")):
        fields = dict(line.split("=", 1) for line in f.read_text(encoding="utf-8").splitlines() if "=" in line)
        key = fields.get("key", "")
        if key.startswith("job:") and "." in key:
            jid, piece = key[4:].split(".", 1)
            out.setdefault(jid, {})[piece] = fields
    return out


def job(jid: str) -> dict[str, dict]:
    got = jobs().get(jid)
    if not got:
        raise SystemExit(f"job: no job '{jid}' in the claims ledger (job.sh show lists them)")
    return got


def state_of(p: dict) -> str:
    st = p.get("state", "open")
    if st == "held" and now() - epoch(p.get("heartbeat", "")) > int(os.environ.get("CLAIM_STALE_SECONDS") or 7200):
        return "stale"
    return "open" if st == "released" else st


def local(path: str) -> Path:
    return Path(os.path.expandvars(os.path.expanduser(path)))


def check(p: dict, at: str = "") -> tuple[bool, str]:
    """Is the artifact really HERE? (yes/no, the proof or the reason)."""
    spec = p.get("artifact", "")
    kind, _, rest = spec.partition(":")
    if kind == "file":
        path = local(at or rest)
        if not path.is_file():
            return False, f"no file at {path}"
        size = path.stat().st_size
        return (True, f"{path} is here, {size} bytes") if size else (False, f"{path} is empty")
    if kind == "marker":
        name, sep, text = rest.partition("::")
        if not sep or not text:
            return False, "a marker artifact is marker:<path>::<text>"
        path = local(at or name)
        try:
            found = text in path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return False, f"no file at {path}"
        return (True, f"'{text}' is in {path}") if found else (False, f"'{text}' is not in {path}")
    if kind == "commit":
        repo, sep, ref = rest.rpartition("@")
        remote, slash, branch = ref.partition("/")
        if not sep or not slash:
            return False, "a commit artifact is commit:<repo path>@<remote>/<branch>"
        sha = at or p.get("reported", "")
        if not re.fullmatch(r"[0-9a-fA-F]{7,40}", sha):
            return False, "no commit was named — pass --at <sha>"
        git = ["git", "-C", str(local(repo))]
        fetched = subprocess.run(git + ["fetch", "-q", remote, branch], capture_output=True, text=True, timeout=120)
        if fetched.returncode != 0:
            return False, f"{ref} could not be fetched here: {(fetched.stderr.strip().splitlines() or ['?'])[-1]}"
        if subprocess.run(git + ["cat-file", "-e", f"{sha}^{{commit}}"], capture_output=True).returncode != 0:
            return False, f"the commit {sha} does not exist here after fetching {ref}"
        if subprocess.run(git + ["merge-base", "--is-ancestor", sha, "FETCH_HEAD"], capture_output=True).returncode != 0:
            return False, f"the commit {sha} is not on {ref}"
        made = subprocess.run(git + ["show", "-s", "--format=%ct", sha], capture_output=True, text=True).stdout.strip()
        if int(made or 0) < epoch(p.get("opened", "")) - CLOCK_SLACK:
            return False, f"the commit {sha} is older than the job — it is not this piece's work"
        return True, f"{sha} is on {ref}"
    return False, f"unknown artifact '{spec}' (file: · marker: · commit:)"


def opts(args: list[str], many: tuple[str, ...] = ()) -> tuple[list[str], dict]:
    words, got, i = [], {m: [] for m in many}, 0
    while i < len(args):
        a = args[i]
        if a == "--tell":
            got["tell"], i = True, i + 1
        elif a.startswith("--"):
            if i + 1 >= len(args):
                raise SystemExit(f"job: {a} needs a value")
            if a[2:] in many:
                got[a[2:]].append(args[i + 1])
            else:
                got[a[2:]] = args[i + 1]
            i += 2
        else:
            words.append(a)
            i += 1
    return words, got


def put(verb: str, jid: str, piece: str, **fields: object) -> None:
    flags = [x for k, v in fields.items() for x in ("--field", f"{k}={v}")]
    rc, out = claim(verb, f"job:{jid}.{piece}", *flags)
    if rc != 0:
        raise SystemExit(out or f"job: claim.sh {verb} failed")
    if "NOT shared" in out:
        print(f"job: {jid}.{piece} is written here but NOT shared — other seats cannot see it yet", file=sys.stderr)


def cmd_new(args: list[str]) -> int:
    words, o = opts(args, ("piece", "after"))
    if len(words) != 1 or not NAME.fullmatch(words[0]) or not o.get("owner") or not o["piece"]:
        print("usage: job.sh new <id> --owner <seat> --piece <name>=<artifact> … [--after <name>=<needs>] "
              "[--item <work item>] [--pace SECONDS]", file=sys.stderr)
        return 2
    jid = words[0]
    pieces = dict(x.split("=", 1) for x in o["piece"] if "=" in x)
    after = dict(x.split("=", 1) for x in o["after"] if "=" in x)
    bad = [x for x in o["piece"] + o["after"] if "=" not in x]
    bad += [n for n, a in pieces.items() if not NAME.fullmatch(n) or a.split(":")[0] not in ("file", "marker", "commit")]
    bad += [f"{n}={d}" for n, d in after.items() if n not in pieces or d not in pieces or n == d]
    if bad:
        print(f"job: not a piece, an artifact or a dependency: {', '.join(bad)}", file=sys.stderr)
        return 2
    sync()
    if jid in jobs():
        print(f"job: '{jid}' already exists", file=sys.stderr)
        return 1
    for name, artifact in pieces.items():
        fields = {"owner": o["owner"], "artifact": artifact}
        for k, v in (("item", o.get("item")), ("pace", o.get("pace")), ("after", after.get(name))):
            if v:
                fields[k] = v
        put("open", jid, name, **fields)
    print(f"job {jid}: {len(pieces)} piece(s) opened")
    return 0


def cmd_split(args: list[str]) -> int:
    words, o = opts(args, ("seat",))
    try:
        weights = {k: float(v) for k, v in (x.split("=", 1) for x in o["seat"])}
    except ValueError:
        weights = {}
    if len(words) != 1 or not weights or any(w <= 0 for w in weights.values()):
        print("usage: job.sh split <id> --seat <seat>=<weight> …", file=sys.stderr)
        return 2
    sync()
    pieces = job(words[0])
    free = [n for n in sorted(pieces) if state_of(pieces[n]) == "open"]
    # largest share still owed gets the next piece: proportional, stable, and exact for any count
    given = {s: 0 for s in weights}
    for name in free:
        to = max(sorted(weights), key=lambda s: weights[s] / (given[s] + 1))
        given[to] += 1
        if pieces[name].get("assigned") != to:
            put("set", words[0], name, assigned=to)
    print(f"split[{len(given)}]{{seat,pieces}}:")
    for s, n in sorted(given.items()):
        print(f'  "{s}","{n}"')
    return 0


def ready(pieces: dict[str, dict], name: str) -> tuple[bool, str]:
    """Can this piece start HERE? A needed piece must be done AND its artifact must check on this machine."""
    need = pieces[name].get("after")
    if not need:
        return True, "needs nothing"
    other = pieces.get(need, {})
    if other.get("state") != "done":
        return False, f"waits for {need}"
    ok, why = check(other, other.get("reported", ""))
    return (True, why) if ok else (False, f"{need} is marked done but is not here: {why}")


def waiting_here(pieces: dict[str, dict]) -> list[tuple[str, bool, str]]:
    return [(n, *ready(pieces, n)) for n in sorted(pieces)
            if state_of(pieces[n]) == "open" and pieces[n].get("assigned", seat()) == seat()]


def cmd_next(args: list[str]) -> int:
    if len(args) != 1:
        print("usage: job.sh next <id>", file=sys.stderr)
        return 2
    sync()
    rows = waiting_here(job(args[0]))
    print(f"next[{len(rows)}]{{piece,ready,why}}:")
    for name, ok, why in rows:
        print(f'  "{name}","{"yes" if ok else "no"}","{why}"')
    return 0 if any(ok for _, ok, _ in rows) else 1


def cmd_claim(args: list[str]) -> int:
    words, o = opts(args)
    if not words:
        print("usage: job.sh claim <id> [<piece>] [--errand <id>]", file=sys.stderr)
        return 2
    sync()
    pieces = job(words[0])
    if len(words) > 1:
        name = words[1]
        if name not in pieces:
            raise SystemExit(f"job: no piece '{name}' in {words[0]}")
        ok, why = ready(pieces, name)
        if not ok:
            print(f"job: {name} cannot start — {why}", file=sys.stderr)
            return 1
        if pieces[name].get("assigned", seat()) != seat():
            print(f"job: {name} is assigned to {pieces[name]['assigned']} — re-balance with job.sh split", file=sys.stderr)
            return 1
    else:
        name = next((n for n, ok, _ in waiting_here(pieces) if ok), "")
        if not name:
            print(f"job: nothing in {words[0]} is ready for {seat()} (job.sh next {words[0]} says why)", file=sys.stderr)
            return 1
    rc, out = claim("take", f"job:{words[0]}.{name}", "--errand", o.get("errand") or f"job-{words[0]}")
    print(out)
    return rc


def cmd_report(args: list[str]) -> int:
    words, o = opts(args)
    if len(words) != 2 or not o.get("at"):
        print("usage: job.sh report <id> <piece> --at <path or commit>", file=sys.stderr)
        return 2
    sync()
    if words[1] not in job(words[0]):
        raise SystemExit(f"job: no piece '{words[1]}' in {words[0]}")
    put("set", words[0], words[1], reported=o["at"], refused="")  # a new report is checked afresh
    print(f"reported: {words[0]}.{words[1]} at {o['at']} — done only when the receiver runs job.sh done")
    return 0


def cmd_done(args: list[str]) -> int:
    words, o = opts(args)
    if len(words) != 2:
        print("usage: job.sh done <id> <piece> [--at <path or commit>]", file=sys.stderr)
        return 2
    sync()
    jid, name = words
    pieces = job(jid)
    if name not in pieces:
        raise SystemExit(f"job: no piece '{name}' in {jid}")
    p = pieces[name]
    if p.get("state") == "done":
        print(f"{jid}.{name} is already done: {p.get('proof')} (checked by {p.get('verified_by')})")
        return 0
    # a file seen where it was made proves nothing about the machine that needs it
    elsewhere = sorted({q.get("seat") or q.get("assigned", "") for q in pieces.values() if q.get("after") == name}
                       - {"", seat()})
    if p.get("seat") == seat() and elsewhere and not p.get("artifact", "").startswith("commit:"):
        print(f"job: {name} was made here and {', '.join(elsewhere)} needs it — the receiver runs `job.sh done`; "
              f"say where it is with `job.sh report`", file=sys.stderr)
        return 1
    at = o.get("at") or p.get("reported", "")
    ok, why = check(p, at)
    if not ok:
        put("set", jid, name, refused=why)
        print(f"refused: {jid}.{name} is not done — {why}", file=sys.stderr)
        return 1
    put("finish", jid, name, proof=why, **({"reported": at} if at else {}))
    print(f"done: {jid}.{name} — {why}")
    return 0


def pace_of(pieces: dict[str, dict], forced: int) -> int:
    """The stated pace, else what the job itself measured (the median of its finished pieces), else an hour."""
    if forced:
        return forced
    stated = next((p["pace"] for p in pieces.values() if str(p.get("pace", "")).isdigit()), "")
    if stated:
        return int(stated)
    took = [epoch(p.get("finished", "")) - epoch(p.get("started", "")) for p in pieces.values()
            if p.get("state") == "done" and p.get("started")]
    return max(60, int(statistics.median(took))) if len(took) >= 2 else DEFAULT_PACE


def stalls(forced: int = 0) -> list[dict]:
    out = []
    for jid, pieces in jobs().items():
        pace = pace_of(pieces, forced)
        for name, p in sorted(pieces.items()):
            st = state_of(p)
            if st == "done":
                continue
            why = ""
            if p.get("refused"):
                why = p["refused"]
            elif st == "stale":
                why = f"{p.get('seat')} stopped answering"
            elif st == "held" and now() - epoch(p.get("started", "")) > 2 * pace:
                why = f"held by {p.get('seat')} for {(now() - epoch(p['started'])) // 60} min; the pace is {pace // 60} min"
            elif st == "open":
                need = pieces.get(p.get("after", ""), {})
                since = epoch(need.get("finished", "")) if need.get("state") == "done" else \
                    0 if p.get("after") else epoch(p.get("opened", ""))
                if since and now() - since > 2 * pace:
                    why = f"ready and not taken for {(now() - since) // 60} min"
            if not why:
                continue
            waiting = [q.get("seat") or q.get("assigned", "") for q in pieces.values() if q.get("after") == name]
            tell = sorted({x for x in [p.get("seat") or p.get("assigned", ""), *waiting, p.get("owner", "")] if x})
            # the minutes move on every look; the stall is the same one, so it is told once
            out.append({"job": jid, "piece": name, "why": why, "sign": re.sub(r"for \d+ min", "for a while", why),
                        "tell": tell, "told": p.get("stall_told", "")})
    return out


def cmd_stalls(args: list[str]) -> int:
    _, o = opts(args)
    sync()
    rows = stalls(int(o.get("pace") or 0))
    print(f"stalls[{len(rows)}]{{job,piece,why,tell,told}}:")
    rc = 0
    for r in rows:
        told = "before" if r["told"] == r["sign"] else "no"
        if o.get("tell") and told == "no":
            line = f"job {r['job']} is stuck at {r['piece']}: {r['why']}"
            flags = [x for t in r["tell"] for x in ("--to", t)]
            sent = subprocess.run(["bash", door("YMIR_JOB_TELL", "fleet/fleet-tell.sh"), *flags, line],
                                  capture_output=True, text=True)
            told = "now" if sent.returncode == 0 else "FAILED"
            if sent.returncode == 0:
                put("set", r["job"], r["piece"], stall_told=r["sign"])
            else:
                rc = 1  # not marked told, so the next look says it again
        print(f'  "{r["job"]}","{r["piece"]}","{r["why"]}","{" ".join(r["tell"])}","{told}"')
    return rc


def cmd_show(args: list[str]) -> int:
    sync()
    every = jobs()
    if args:
        every = {args[0]: job(args[0])}
    rows = [(j, n, p) for j, ps in every.items() for n, p in sorted(ps.items())]
    print(f"jobs[{len(rows)}]{{job,piece,state,holder,assigned,after,owner,proof_or_refusal}}:")
    for j, n, p in rows:
        holder = p.get("seat", "") if state_of(p) in ("held", "stale") else p.get("verified_by", "")
        print("  " + ",".join(f'"{v}"' for v in (j, n, state_of(p), holder, p.get("assigned", ""), p.get("after", ""),
                                                  p.get("owner", ""), p.get("proof") or p.get("refused", ""))))
    return 0


def main(argv: list[str]) -> int:
    verbs = {"new": cmd_new, "split": cmd_split, "claim": cmd_claim, "next": cmd_next, "report": cmd_report,
             "done": cmd_done, "stalls": cmd_stalls, "show": cmd_show}
    if argv and argv[0] in verbs:
        return verbs[argv[0]](argv[1:])
    print(__doc__)
    return 0 if argv[:1] in (["-h"], ["--help"]) else 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
