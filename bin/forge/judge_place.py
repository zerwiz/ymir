#!/usr/bin/env python3
# card:
#   id: judge-place
#   name: The seats of the judges
#   does: ask the governor how many judges may sit now and on which seats, seat a judge on another seat over its road, and bring its report home to the heart
#   when: several pull requests wait for a judge; seat judges in parallel; the review queue is long; a judge on another machine
#   run: bin/forge/judge_place.py plan --me <host>
#   effect: read, write, network
#   test: bin/forge/tests/test_judge_place.sh
#   reason: judge-merge carries out a verdict that exists and the governor only judges one machine; no door planned judges across seats or fetched a remote judge's report
# end card
"""judge_place.py — where the next judges sit, asked of the governor, and the road to a judge on another seat (plan 407).

Called by bin/forge/review-watch.sh (the keeper, on the heart).

  plan   --me H [--no-local]         one line per judge that may be seated NOW, in order: <host>. A seat gets another
                                     judge while the governor says it has room and its measured free cores and
                                     memory still carry one more — but never more than the cap (plan 429): ONE judge
                                     at a time across the fleet, so a night of PRs is read in turn and not by a
                                     judge each. YMIR_JUDGE_CAP=<n> sets it; 0 leaves the governor alone to decide.
  seat   --me H --host S --url U [--head SHA]   (the heart) seat the judge of U on seat S over its road and record it here
  pull   --me H                      (the heart) fetch the finished reports of judges seated on other seats, and record
                                     each one's tripwire answer (`wire=<code> <words>`) while its tree still stands
  remote-seat --url U --merger H     (the seat) seat the judge here; the heart H alone carries out its verdict
  wire   --host S --review R [--task T]
                                     (the heart) the judge-tree tripwire of review R, run on the seat S that holds the
                                     tree. Prints `JUDGE_WIRE <code> <words>`.

What a judge is reckoned to cost, until the seat's own load shows it (YMIR_JUDGE_WARMUP seconds, default 300):
`hosts.<host>.governor.judge_cores` (else YMIR_GOV_JUDGE_CORES, 2) and `judge_mem_mb` (else YMIR_GOV_JUDGE_MEM_MB,
2048). `hosts.<host>.judges: false` keeps a seat out. Only roles heart, forge and dev seat a judge.

Exit: 0 ok · 1 not seated, or nothing could be measured · 2 usage · 3 (seat) this pull request is refused, the seat is
sound. wire: 0 clean · 1 tripped · 2 the tree could not be searched.
"""
import argparse
import calendar
import csv
import glob
import io
import json
import os
import re
import shlex
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT / "bin" / "fleet"))

import room  # noqa: E402 — the one reader of the fleet's room and the governor's verdict

JUDGE_ROLES = {"heart", "forge", "dev"}


def env_int(name, default):
    try:
        return int(os.environ.get(name, ""))
    except ValueError:
        return default


def resolve(kind):
    """The home, state or data shelf, through the one door (bin/vault/hoard-lib.sh)."""
    fn = {"home": "ymir_home_root", "state": "hoard_state_dir", "data": "hoard_data_dir"}[kind]
    out = subprocess.run(["bash", "-c", f'. "$1" && {fn} R && printf %s "$R"', "-", str(ROOT / "bin/vault/hoard-lib.sh")],
                         capture_output=True, text=True, timeout=30).stdout.strip()
    if not out:
        raise SystemExit(f"judge-place: the {kind} dir is unresolved")
    return out


def read_record(path):
    try:
        text = Path(path).read_text(errors="replace")
    except OSError:
        return {}
    return dict(line.split("=", 1) for line in text.splitlines() if "=" in line)


def review_key(repo, n):
    owner, name = repo.lower().split("/", 1)
    return f"pr-{owner}--{name}-{n}"


def parse_url(url):
    m = re.match(r"^https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/pull/([0-9]+)$", url)
    if not m:
        raise SystemExit(f"judge-place: not a pull request url: {url}")
    return m.group(1), m.group(2)


# ── the one verdict record (plan 439) ────────────────────────────────────────
# Every decision after the judge (the merge door, rework-spawn, the wake text) reads THIS record and never a
# sentence in a report. judge_place.py is its only writer: a value carrying a newline, a control character or
# a second head is refused here, so a reworded or hostile report can never retarget or flip a verdict.
VERDICT_SCHEMA = 1
VERDICT_WORDS = ("APPROVE", "NEEDS-REWORK")
_REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
_HEAD_RE = re.compile(r"^[0-9a-f]{40}$")


def verdict_dir(state, repo, n):
    slug = repo.lower().replace("/", "-")
    slug = re.sub(r"[^a-z0-9._-]", "-", slug)
    return Path(state) / "verdicts" / f"{slug}-{int(n)}"


def verdict_path(state, repo, n, head):
    return verdict_dir(state, repo, n) / f"{head}.json"


def _clean(value, limit=4000):
    """A single-line printable string, or None when it could carry a newline or a control byte."""
    if not isinstance(value, str) or "\n" in value or "\r" in value or "\x00" in value:
        return None
    if len(value) > limit or any(not c.isprintable() for c in value):
        return None
    return value


def verdict_fault(doc):
    """The schema and the single-line law, checked before any record is written. Empty string = sound."""
    if not isinstance(doc, dict):
        return "the verdict record is not an object"
    if doc.get("schema") != VERDICT_SCHEMA:
        return "the verdict record names no known schema"
    repo = doc.get("repo")
    if not isinstance(repo, str) or not _REPO_RE.fullmatch(repo):
        return "repo is not owner/name"
    if not isinstance(doc.get("pr"), int) or isinstance(doc.get("pr"), bool) or doc["pr"] < 0:
        return "pr is not a number"
    head = doc.get("head")
    if not isinstance(head, str) or not _HEAD_RE.fullmatch(head):
        return "head is not a 40-character commit id"
    if doc.get("verdict") not in VERDICT_WORDS:
        return "verdict is neither APPROVE nor NEEDS-REWORK"
    count = doc.get("count")
    if not isinstance(count, int) or isinstance(count, bool) or count < 0:
        return "count is not a whole number"
    for key in ("review", "judge", "time", "judged_at", "report"):
        if _clean(doc.get(key, ""), 2000) is None:
            return f"{key} is not a single printable line"
    if not doc.get("review"):
        return "review is empty"
    if not doc.get("time"):
        return "time is empty"
    jh = doc.get("judged_head", "")
    if jh and (not isinstance(jh, str) or not _HEAD_RE.fullmatch(jh)):
        return "judged_head is not a commit id"
    if jh and jh != head:
        return "the report judged a different head"
    items = doc.get("items")
    if not isinstance(items, list) or len(items) > 200:
        return "items is not a bounded list"
    for item in items:
        if not isinstance(item, str) or not item.strip() or _clean(item, 2000) is None:
            return "an item is not a single printable line"
    return ""


def parse_report(path):
    """Read a judge's report ONCE, into the fields the verdict record carries."""
    try:
        text = Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return {"verdict": "UNKNOWN", "count": 0, "items": [], "judged_head": ""}
    lines = text.splitlines()
    result, count, cell = "UNKNOWN", "", ""
    found_block = False
    for i in range(len(lines) - 1, -1, -1):
        if re.match(r"^\s*verdict\[\d+\]\{result,count,list,seal\}:\s*$", lines[i]):
            found_block = True
            body = next((l for l in lines[i + 1:] if l.strip()), "")
            try:
                row = next(csv.reader(io.StringIO(body.strip()), skipinitialspace=True))
            except Exception:
                row = []
            r = (row[0] if row else "").strip().upper()
            if "NEEDS-REWORK" in r and "APPROVE" not in r:
                result = "NEEDS-REWORK"
            elif r == "APPROVE":
                result = "APPROVE"
            count = row[1].strip() if len(row) > 1 else ""
            cell = row[2].strip() if len(row) > 2 else ""
            break
    if result == "UNKNOWN" and not found_block:
        # the older one-line shape (verdict: NEEDS-REWORK / conclusion: APPROVE) is still read, never guessed
        words = re.findall(r"(?im)^\s*(?:verdict|result|conclusion)\s*:\s*\**\s*(APPROVE|PASS|NEEDS[- ]REWORK|REFUSE)", text)
        if words:
            w = words[-1].upper().replace(" ", "-")
            result = "APPROVE" if w in ("APPROVE", "PASS") else "NEEDS-REWORK"
        else:
            blob = text.upper()
            if "NEEDS-REWORK" in blob or "NEEDS REWORK" in blob:
                result = "NEEDS-REWORK"
            elif "APPROVE" in blob:
                result = "APPROVE"
    items = []
    if cell:
        parts = [p.strip() for p in re.split(r"\s(?=\d+[.)]\s)", " " + cell) if p.strip()]
        items = parts
    if not items:
        m = re.search(r"(?ms)^## Findings\s*$(.*?)(?=^## |\Z)", text)
        if m:
            items = [re.sub(r"^\s*(?:[-*]\s*)?", "", l).strip() for l in m.group(1).splitlines() if l.strip()][:60]
    try:
        n = int(re.sub(r"[^0-9]", "", count)) if count else len(items)
    except ValueError:
        n = len(items)
    heads = re.findall(r"judged-head:\s*([0-9a-f]{40})", text)
    return {"verdict": result, "count": n, "items": items, "judged_head": heads[-1] if heads else ""}


def record_verdict(args):
    state = resolve("state")
    try:
        repo, n = parse_url(args.url) if args.url else (args.repo, str(int(args.pr)))
    except (ValueError, TypeError):
        print("judge-place: record needs --repo owner/name --pr <n>", file=sys.stderr)
        return 2
    if not repo or not _REPO_RE.fullmatch(repo) or not re.fullmatch(r"[0-9]+", str(n)):
        print("judge-place: record needs --repo owner/name --pr <n>", file=sys.stderr)
        return 2
    head = (args.head or "").strip()
    if not _HEAD_RE.fullmatch(head):
        print("judge-place: record refused — the head is not a 40-character commit id", file=sys.stderr)
        return 1
    rid = (args.review or f"pr-{repo.lower().replace('/', '--')}-{n}-review").strip()
    report = args.report or ""
    if not report or not os.path.isfile(report):
        print("judge-place: record refused — the judge's report is not readable", file=sys.stderr)
        return 1
    judge_file = args.judge_file or os.path.join(state, ".reviewed", rid + ".judged")
    has_judged = os.path.isfile(judge_file)
    judged_mtime = os.stat(judge_file).st_mtime if has_judged else os.stat(report).st_mtime
    if not has_judged:
        args.reingest = True  # a by-hand read on a shelf with no judged record always reflects the current report
    judged_at = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(judged_mtime))
    path = verdict_path(state, repo, n, head)
    existing = None
    if path.is_file():
        try:
            existing = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            existing = None
    parsed = parse_report(report)
    jh = parsed["judged_head"]
    if jh and jh != head:
        print(f"judge-place: record refused — the report judged {jh[:12]}, not {head[:12]}", file=sys.stderr)
        return 1
    doc = {"schema": VERDICT_SCHEMA, "repo": repo.lower(), "pr": int(n), "head": head, "review": rid,
           "judge": (args.judge or rid), "verdict": parsed["verdict"], "count": int(parsed["count"]),
           "items": parsed["items"], "judged_head": jh,
           "time": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
           "judged_at": judged_at, "judged_mtime": float(judged_mtime),
           "report": os.path.abspath(report), "report_mtime": os.stat(report).st_mtime}
    fault = verdict_fault(doc)
    if fault:
        print(f"judge-place: record refused — {fault}", file=sys.stderr)
        return 1
    # A second judge on one head cannot flip or add a verdict: the first record stands unless a NEW judge was
    # seated (a newer judged record) or the door explicitly re-reads a rewritten report after a void (P-0172).
    if existing:
        old_judged = str(existing.get("judged_at") or "")
        try:
            old_jm = float(existing.get("judged_mtime", _epoch(old_judged)))
        except (TypeError, ValueError):
            old_jm = _epoch(old_judged)
        newer_judge = judged_mtime > old_jm + 1e-6
        if not args.reingest and not newer_judge:
            # ONE HEAD, ONE RECORD: a report changed after it was read (or a second judge's report) never flips
            # the recorded verdict; a NEW judge seated at this head (newer judged record) or a reword after a void
            # (--reingest) is the only road to a new record.
            if existing.get("verdict") != doc["verdict"] or existing.get("items") != doc["items"]:
                print("judge-place: another verdict for this head is ignored — the recorded verdict stands", file=sys.stderr)
            print(str(path))
            return 0
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(doc, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)
    print(str(path))
    return 0


def _epoch(iso):
    try:
        return calendar.timegm(time.strptime(iso, "%Y-%m-%dT%H:%M:%SZ"))
    except (ValueError, TypeError, OverflowError):
        return 0.0


def show_verdict(args):
    state = resolve("state")
    repo = args.repo or ""
    try:
        n = int(args.pr)
    except (TypeError, ValueError):
        print("judge-place: show needs --repo owner/name --pr <n>", file=sys.stderr)
        return 2
    head = (args.head or "").strip()
    path = verdict_path(state, repo, n, head) if repo and _HEAD_RE.fullmatch(head) else None
    if not path or not path.is_file():
        print("judge-place: no verdict record for that head", file=sys.stderr)
        return 1
    print(path.read_text(encoding="utf-8"), end="")
    return 0


# ── plan ─────────────────────────────────────────────────────────────────────
def cost(row, name, env, default):
    v = ((row or {}).get("governor") or {}).get(name)
    return float(v) if isinstance(v, (int, float)) else float(env_int(env, default))


def warming(state, me):
    """Judges seated so recently that the seat's measured load does not show them yet: host → count."""
    out, warm, now = {}, env_int("YMIR_JUDGE_WARMUP", 300), time.time()
    for side in glob.glob(os.path.join(state, ".reviewed", "*.judged")):
        try:
            if now - os.stat(side).st_mtime >= warm:
                continue
        except OSError:
            continue
        host = read_record(side).get("seat") or me
        out[host] = out.get(host, 0) + 1
    return out


def judge_cap():
    """The most judges the fleet seats at once (plan 429, law 2): one by default; 0 means only the governor's room limits."""
    n = env_int("YMIR_JUDGE_CAP", 1)
    return 200 if n <= 0 else n


def plan(doc, hosts, me, warm, no_local=False, most=None, inflight=0):
    """→ the hosts for the next judges, in order: always the seat with the most headroom left, never above the cap.

    A judge already sitting takes a cap slot first: `inflight` (judges the keeper counts as in flight here, which
    a dead judge leaves after YMIR_JUDGE_MAX_AGE) or `warm` (judges seated lately on any seat), whichever is more."""
    most = judge_cap() if most is None else most
    most = max(0, most - max(int(inflight or 0), sum(warm.values())))
    seats = []
    for c in doc.get("machines") or []:
        h, row = c["host"], hosts.get(c["host"]) or {}
        if h == me and no_local:
            continue
        if h != me and not (JUDGE_ROLES & set(row.get("roles") or []) and room.road_of(row)):
            continue
        if row.get("judges") is False or not c.get("reachable") or (c.get("heavy_state") or c.get("state")) != "room":
            continue
        if (c.get("chill") or {}).get("paused"):
            continue
        cores, mem = c.get("cores") or 0, c.get("memory") or {}
        load = (c.get("load") or {}).get("5m")
        free = None if load is None else cores - load
        if not cores or free is None or mem.get("available_mb") is None:
            continue  # nobody measured it: never a guess of room
        gov = row.get("governor") or {}
        floor = gov.get("free_cores_heavy")
        floor = float(floor) if isinstance(floor, (int, float)) else max(2.0, cores / 4.0)
        seats.append({
            "host": h, "cores": cores, "free": float(free), "floor": floor,
            "mem": float(mem["available_mb"]), "mem_floor": (mem.get("total_mb") or 0) * 0.15,
            "cost_c": cost(row, "judge_cores", "YMIR_GOV_JUDGE_CORES", 2),
            "cost_m": cost(row, "judge_mem_mb", "YMIR_GOV_JUDGE_MEM_MB", 2048),
            "taken": warm.get(h, 0),
        })
    out = []
    while len(out) < most:
        fit = []
        for s in seats:
            free = s["free"] - s["taken"] * s["cost_c"]
            mem = s["mem"] - (s["taken"] + 1) * s["cost_m"]
            # the governor already says room for one; each further one must still leave the floor standing
            if (s["taken"] == 0 or free - s["cost_c"] >= 0) and free >= s["floor"] and mem >= s["mem_floor"]:
                fit.append((free / s["cores"], s["host"], s))
        if not fit:
            return out
        best = max(fit, key=lambda f: (f[0], f[1]))[2]
        best["taken"] += 1
        out.append(best["host"])
    return out


# ── the roads ────────────────────────────────────────────────────────────────
def ssh(road, script, timeout):
    cmd = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", road, "bash -lc " + shlex.quote(script)]
    try:
        return subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except (subprocess.TimeoutExpired, OSError) as e:
        return subprocess.CompletedProcess(cmd, 124, "", str(e))


PIN = 'cd "${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}" || exit 9; '


def road_for(home, host):
    road = room.road_of(room.registry(home).get(host) or {})
    if not road:
        raise SystemExit(f"judge-place: no road to {host} in the fleet registry")
    return road


def answer_fault(doc, planned):
    """Why a seat's answer may not be recorded, or "". The record is key=value lines and the merge door reads the LAST
    one, so a value holding a line break or a key would retarget the approval to another pull request."""
    head = doc.get("head")
    if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40}", head):
        return "the head is not a commit id"
    if planned and head != planned:
        return "the head is not the one the judge was asked for"
    for k in ("report", "status", "judged", "marker"):
        v = doc.get(k)
        if not isinstance(v, str) or not v.startswith("/") or not v.isprintable() or "=" in v:
            return f"the {k} path is not a plain absolute path"
    return ""


def seat(args):
    home, state = resolve("home"), resolve("state")
    repo, n = parse_url(args.url)
    r = ssh(road_for(home, args.host), PIN + "python3 bin/forge/judge_place.py remote-seat --url "
            + shlex.quote(args.url) + " --merger " + shlex.quote(args.me), env_int("YMIR_JUDGE_SEAT_TIMEOUT", 600))
    rows = [line[11:] for line in r.stdout.splitlines() if line.startswith("JUDGE_SEAT ")]
    if not rows:
        why = (r.stderr.strip() or r.stdout.strip() or f"exit {r.returncode}").splitlines()[-1][:200]
        print(f"judge-place: {args.host} did not answer with a seat — {why}", file=sys.stderr)
        return 1
    try:
        doc = json.loads(rows[-1])
    except ValueError:
        doc = None
    if isinstance(doc, dict) and doc.get("state") == "skipped":
        # about this pull request (another judge holds it, the head is already judged): the seat keeps its place
        print(f"judge-place: {args.host} passed this pull request by — {str(doc.get('why'))[:200]!r}", file=sys.stderr)
        return 3
    if not isinstance(doc, dict) or doc.get("state") != "seated" or not doc.get("head"):
        why = doc.get("why") if isinstance(doc, dict) else "its answer is not a record"
        print(f"judge-place: {args.host} seated no judge — {str(why)[:200]!r}", file=sys.stderr)
        return 1
    fault = answer_fault(doc, args.head)
    if fault:
        print(f"judge-place: {args.host} seated no judge — its answer is refused: {fault}", file=sys.stderr)
        return 1
    reviewed = Path(state) / ".reviewed"
    reviewed.mkdir(parents=True, exist_ok=True)
    key = review_key(repo, n)
    rid = key + "-review"
    record = {"review": rid, "task": key, "repo": repo, "pr": n, "head": doc["head"], "url": args.url,
              "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "seat": args.host,
              "remote_report": doc["report"], "remote_status": doc["status"], "remote_judged": doc["judged"],
              "remote_marker": doc["marker"]}
    (reviewed / f"{rid}.judged").write_text("".join(f"{k}={v}\n" for k, v in record.items()))
    (reviewed / f"{key}.{doc['head']}").write_text(f"review={rid}\nseat={args.host}\n")
    return 0


def remote_seat(args):
    home = resolve("home")
    repo, n = parse_url(args.url)
    project = clone_of(home, repo)
    if not project:
        print("JUDGE_SEAT " + json.dumps({"state": "refused", "why": f"no local clone of {repo} on this seat"}))
        return 1
    env = dict(os.environ, YMIR_REPLY_TO=f"arm:{args.merger}")
    spine = os.environ.get("YMIR_JUDGE_SPINE") or str(ROOT / "bin/agents/eindri-review-spawn.sh")
    r = subprocess.run(["bash", spine, "--pr", args.url, "--project", project, "--merger", args.merger],
                       env=env, capture_output=True, text=True)
    key = review_key(repo, n)
    rid = key + "-review"
    lines = [line.strip() for line in r.stdout.splitlines() if line.strip().startswith(f'"{key}",')]
    if r.returncode != 0 or not lines or not lines[-1].endswith('"seated"'):
        why = lines[-1] if lines else (r.stderr.strip().splitlines() or [f"spine exit {r.returncode}"])[-1]
        state = "refused"
        skipped = re.search(r'"skipped","(.*)"$', why)
        if r.returncode == 0 and skipped:  # a spine skip is about this PR, unless the whole seat has review off
            why = skipped.group(1)
            state = "refused" if why.startswith("YMIR_AUTO_REVIEW") else "skipped"
        print("JUDGE_SEAT " + json.dumps({"state": state, "why": why[:200]}))
        return 1
    report = re.findall(r'"([^"]*)"', lines[-1])[5]
    state = os.path.dirname(os.path.dirname(report))
    judged = os.path.join(state, ".reviewed", rid + ".judged")
    head = read_record(judged).get("head", "")
    if head:
        # THIS SEAT HOLDS NO JUDGED RECORD: the merge door acts only on one, so nothing can be merged from here.
        # The record moves aside (the heart writes its own) and still dates the report and the status.
        os.replace(judged, judged + ".remote")
        judged += ".remote"
    print("JUDGE_SEAT " + json.dumps({
        "state": "seated" if head else "refused", "why": "" if head else "the spine recorded no head", "head": head,
        "report": report, "status": os.path.join(state, rid + ".status"), "judged": judged,
        "marker": os.path.join(resolve("state"), ".reviewed", f"{key}.{head}")}))
    return 0 if head else 1


def clone_of(home, repo):
    """This seat's own clone of the repository: the registry's path when it is here, else ~/ymir-style by origin."""
    want = repo.lower()

    def origin(path):
        r = subprocess.run(["git", "-C", path, "remote", "get-url", "origin"], capture_output=True, text=True)
        url = re.sub(r"\.git$", "", r.stdout.strip())
        return "/".join(re.split(r"[:/]", url)[-2:]).lower() if r.returncode == 0 else ""

    tries = []
    try:
        import yaml
        path = os.environ.get("PROJECTS_YAML") or os.path.join(home, "hodd", "identity", "projects.yaml")
        with open(path) as fh:
            doc = yaml.safe_load(fh) or {}
        for row in doc.get("projects") or []:
            g = (row or {}).get("git") or {}
            if f"{g.get('owner', '')}/{g.get('repo', '')}".lower() == want:
                for k in ("local_clone", "repo"):
                    v = row.get(k)
                    if isinstance(v, str) and v:
                        tries.append(os.path.expanduser(os.path.expandvars(v.replace("$YMIR_HOME", home))))
    except (ImportError, OSError, ValueError):
        pass
    for p in tries:  # the registry's own word, as the keeper reads it
        if os.path.exists(os.path.join(p, ".git")):
            return p
    for p in (os.path.expanduser("~/" + want.split("/")[1]), str(ROOT)):  # a guess: only with the right origin
        if os.path.exists(os.path.join(p, ".git")) and origin(p) == want:
            return p
    return str(ROOT) if origin(str(ROOT)) == want else None


def wire_answer(host, rid, task):
    """The tripwire of a judge that sat on another seat: its tree and its seat record are there. Anything but that
    seat's own answer, with the exit to match, is "could not search" — never clean. → (code, one printable line)."""
    road = room.road_of(room.registry(resolve("home")).get(host) or {})
    if not road:
        return 2, f"no road to {host} in the fleet registry"
    r = ssh(road, PIN + f"bash bin/forge/judge-merge.sh wire {shlex.quote(rid)} {shlex.quote(task or '')}",
            env_int("YMIR_JUDGE_WIRE_TIMEOUT", 180))
    rows = re.findall(r"(?m)^JUDGE_WIRE ([012]) (.+)$", r.stdout)
    if not rows or int(rows[-1][0]) != r.returncode:
        last = (r.stderr.strip() or r.stdout.strip() or "no words").splitlines()[-1]
        code, why = 2, f"exit {r.returncode}: {last}"
    else:
        code, why = int(rows[-1][0]), rows[-1][1]
    return code, "".join(c for c in why if c.isprintable())[:300]


def wire(args):
    code, why = wire_answer(args.host, args.review, args.task or "")
    print(f"JUDGE_WIRE {code} {why}")
    return code


# ── the verdicts come home ───────────────────────────────────────────────────
def pull(args):
    home, state = resolve("home"), resolve("state")
    reviewed, reports = Path(state) / ".reviewed", Path(state) / "eindri-reports"
    reports.mkdir(parents=True, exist_ok=True)
    for side in sorted(glob.glob(str(reviewed / "*.judged"))):
        rec = read_record(side)
        host, rid, head = rec.get("seat"), rec.get("review"), rec.get("head")
        if not host or host == args.me or not rid or (reviewed / f"{rid}.{head}.acted").exists():
            continue
        report = reports / f"{rid}.md"
        if report.exists() and report.stat().st_mtime >= os.stat(side).st_mtime:
            continue
        q = {k: shlex.quote(rec.get("remote_" + k, "")) for k in ("report", "status", "judged")}
        road = room.road_of(room.registry(home).get(host) or {})
        r = ssh(road, f'[ {q["status"]} -nt {q["judged"]} ] && tail -n1 {q["status"]}; echo ---REPORT---; '
                      f'[ {q["report"]} -nt {q["judged"]} ] && cat {q["report"]}; true', 60) if road else None
        status, text = "", ""
        if r is not None and r.returncode == 0 and "---REPORT---\n" in r.stdout:
            status, text = r.stdout.split("---REPORT---\n", 1)
        word = status.strip().split(":", 1)[0].split(" ")[0]
        if word in ("done", "needs-decision") and text.strip():
            # THE TREE STILL STANDS HERE, SO SEARCH IT NOW (judge of #1175, plan 407). The merge door runs after this
            # pass, and by then the seat-reap sweep may have reaped the judge's tree (worktree-reap.py reaps a closed
            # `done:` judge tree whose work is on the remote), so the wire would answer 2 for ever and the approval
            # would be held with no settle and no wake. The answer is recorded on this head's judged record as
            # `wire=<code> <words>` and the door reads it instead of asking a seat that no longer has a tree.
            if not rec.get("wire"):
                code, why = wire_answer(host, rid, rec.get("task", ""))
                with open(side, "a", encoding="utf-8") as fh:
                    fh.write(f"wire={code} {why}\n")
                rec["wire"] = f"{code} {why}"
            report.write_text(text)
            print(f"judge-place: the verdict of {rid} came home from {host}")
        elif word == "failed" or time.time() - os.stat(side).st_mtime > env_int("YMIR_JUDGE_MAX_AGE", 7200):
            expire(state, side, rec, road, "the judge failed" if word == "failed" else "no verdict in time")
    return 0


def expire(state, side, rec, road, why):
    """A judge on another seat that gave no verdict: let go there and here so the head is placed again — twice,
    then the helm is told once and the record stays."""
    reviewed = Path(state) / ".reviewed"
    rid, head, repo, n, host = (rec.get(k, "") for k in ("review", "head", "repo", "pr", "seat"))
    count = reviewed / f"{rid}.{head}.replaced"
    times = len(count.read_text().splitlines()) if count.exists() else 0
    if times >= 2:
        woke = reviewed / f"{rid}.{head}.woke-helm"
        if not woke.exists():
            with open(os.path.join(state, ".wake-queue"), "a") as fh:
                fh.write(f"{time.strftime('%Y-%m-%d %H:%M %Z')} — review-watch: {repo} PR #{n} head {head[:12]}: "
                         f"{why} on {host}, three seats tried; seat a judge by hand\tclass=report\n")
            woke.touch()
        return
    r = ssh(road, PIN + f"bash bin/agents/claim.sh release {shlex.quote(f'pr:{repo}#{n}')} --role judge; "
            f"rm -f {shlex.quote(rec.get('remote_marker', ''))}", 120) if road else None
    if r is None or r.returncode != 0:
        print(f"judge-place: {rid} — {why}, and {host} cannot be reached to let go; asked again next pass")
        return
    with open(count, "a") as fh:
        fh.write(f"{host} {why}\n")
    os.remove(side)
    (reviewed / f"{rid[:-len('-review')]}.{head}").unlink(missing_ok=True)
    print(f"judge-place: {rid} — {why} on {host}; the head is placed again")


def main(argv):
    ap = argparse.ArgumentParser(prog="judge_place.py", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("verb", choices=["plan", "seat", "pull", "remote-seat", "wire", "record", "show"])
    ap.add_argument("--me", default=room.this_host())
    ap.add_argument("--host")
    ap.add_argument("--url")
    ap.add_argument("--head", help="seat: the head the judge is asked for; another one is refused")
    ap.add_argument("--merger")
    ap.add_argument("--review")
    ap.add_argument("--task")
    ap.add_argument("--no-local", action="store_true")
    ap.add_argument("--inflight", type=int, default=0, help="plan: judges already in flight (counted against the cap)")
    ap.add_argument("--repo", help="record/show: owner/name")
    ap.add_argument("--pr", help="record/show: pull request number")
    ap.add_argument("--report", help="record: the judge's report path")
    ap.add_argument("--judge-file", help="record: the judged record whose mtime dates the judgement")
    ap.add_argument("--judge", help="record: the judge's name")
    ap.add_argument("--reingest", action="store_true", help="record: re-read a report rewritten after a void")
    args = ap.parse_args(argv)
    if args.verb == "plan":
        home, state = resolve("home"), resolve("state")
        doc = room.fleet(home, fresh=True)
        if not any(c.get("reachable") for c in doc.get("machines") or []):
            print("judge-place: no machine could be measured", file=sys.stderr)
            return 1
        for h in plan(doc, room.registry(home), args.me, warming(state, args.me), args.no_local, inflight=args.inflight):
            print(h)
        return 0
    if args.verb == "seat" and args.host and args.url:
        return seat(args)
    if args.verb == "remote-seat" and args.url and args.merger:
        return remote_seat(args)
    if args.verb == "wire" and args.host and args.review:
        return wire(args)
    if args.verb == "pull":
        return pull(args)
    if args.verb == "record":
        return record_verdict(args)
    if args.verb == "show":
        return show_verdict(args)
    ap.print_usage(sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
