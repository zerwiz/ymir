#!/usr/bin/env python3
"""landing_owed.py — finished work is not landed until a pull request carries it (plan 410, Part A).

A worker finished, its push was refused or never made, it filed a report, the helm receipted the report, and nobody
pushed. The work was done and invisible (plan 410 §1: Valaskjálf, Himinbjörg, plan 405's wiring). This door reads
an errand's report the way the terminal act wrote it (the `## Record` block of bin/agents/eindri-acclaim.sh) and
says whether the work is OWED: commits on no remote, or a branch no pull request carries.

  landing_owed.py owed <errand> [--state DIR] [--no-check] [--hint TEXT]
        one errand: prints its owed row as JSON and exits 3, or prints nothing and exits 0 (landed, or nothing to
        land). --no-check never asks GitHub (the digest's road); --hint is the report line the Veil holds.
  landing_owed.py refused --branch B [--repo DIR] [--why TEXT] [--state DIR]
        a push was refused (the pre-push hook calls this): record it under <state>/landing/refused/ and wake the arm
        ONCE per branch and tip, naming the branch and the command that lands it. Never fails the caller.
  landing_owed.py first-line <errand> [--state DIR]
        the line a report opens with when the errand's push was refused and its branch has not reached the remote
        since (`PUSH REFUSED: <branch> — <why>`); the terminal act (bin/agents/eindri-acclaim.sh) puts it first.
  landing_owed.py clock [--state DIR] [--hours 24] [--days 14] [--max 40] [--dry-run]
        the daily landing clock: every errand that finished more than --hours ago with no pull request is named in
        ONE wake, and each errand and each branch is named once (plan 404: a standing fault rings once).
        A report with no `## Record` block, or no report at all, is read from git: the errand's own branch.
        The same verb behind the front door: `ymir landing clock`.

Owed means one of:  unpushed (commits on no remote) · push refused · parked, no PR · pushed, no PR · PR state unread.
A report whose line or status names an OPEN or MERGED pull request is landed; a closed, unmerged PR lands nothing.

Env: LANDING_GH (the gh door, default gh) · LANDING_BOUND (seconds per GitHub question, default 20) ·
     YMIR_STATE_DIR / BROKK_HELM_STATE (the helm's state; a seat's own override is ignored, as the wake lib does).
Exit: 0 nothing owed · 1 a fault · 2 usage · 3 owed (the `owed` verb only). The clock exits 0 whether or not it woke:
owed work is a state, and a cron job that exits non-zero is read as a failed job.
"""
# card:
#   id: landing-owed
#   does: say whether a finished errand's work is landed (a PR carries it) or owed, record a refused push, and run the daily landing clock
#   when: work never landed; receipt is not landed; push refused; finished errand with no PR; owed push
#   run: python3 bin/forge/landing_owed.py owed <errand>
#   effect: read, write, network
#   test: bin/forge/tests/test_landing_owed.sh
#   reason: the landing rows measure branches, the Veil measures receipts; neither says an errand's own work is still on one disk
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print(__doc__)
    raise SystemExit(0)

import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PR_URL = re.compile(r"https://[\w.:-]+/[^\s)>\]\"']+/pulls?/\d+")
REFUSED = re.compile(r"push (was )?refused|PUSH REFUSED|refused (the|this) push", re.I)
BRANCH_IN_TEXT = re.compile(r"\b((?:eindri|agent|claude|yggdrasil)/[A-Za-z0-9._/-]+)")
GH = os.environ.get("LANDING_GH", "gh")
BOUND = int(os.environ.get("LANDING_BOUND", "20") or 20)


def run(argv: list[str], cwd: str | None = None, timeout: int = BOUND) -> tuple[int, str]:
    try:
        done = subprocess.run(argv, cwd=cwd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return done.returncode, (done.stdout or "").strip()
    except Exception as exc:  # a door that cannot answer has said nothing
        return 127, str(exc)


def helm_state(given: str = "") -> Path:
    """The helm's state, by the rule of eindri_helm_state: a seat's own override never redirects the arm's ground."""
    if given:
        return Path(given)
    ov = os.environ.get("BROKK_STATE_OVERRIDE", "")
    if ov and ov == os.environ.get("BROKK_MACHINE_STATE_DIR", ""):
        ov = ""
    st = os.environ.get("BROKK_HELM_STATE", "") or ov or os.environ.get("YMIR_STATE_DIR", "")
    if not st:
        rc, out = run(["bash", "-c", '. "$1/bin/vault/hoard-lib.sh" >/dev/null 2>&1 && hoard_state_dir s && printf %s "$s"',
                       "_", str(ROOT)], timeout=10)
        st = out if rc == 0 else ""
    if not st:
        raise SystemExit("landing: the state dir did not resolve\nhelp: set YMIR_STATE_DIR")
    return Path(st)


def stamp_now() -> str:
    tz = os.environ.get("YMIR_TZ")
    if tz:
        os.environ["TZ"] = tz
        time.tzset()
    return time.strftime("%Y-%m-%d %H:%M %Z")


def queue_wake(state: Path, line: str) -> None:
    """The durable wake, in the shape bin/agents/eindri-wake-lib.sh writes: a Sol stamp, the line, a class field."""
    state.mkdir(parents=True, exist_ok=True)
    flat = " ".join(line.split())
    with open(state / ".wake-queue", "a", encoding="utf-8") as fh:
        fh.write(f"{stamp_now()} — {flat}\tclass=report\n")


# ── the report, as the terminal act wrote it ──────────────────────────────────────────────────────────────────────
def record(text: str) -> dict:
    """The last `## Record` block: commit, branch, repo, machine, where. Hand-written records are read leniently."""
    if "## Record" not in text:
        return {}
    block = text.rsplit("## Record", 1)[1]
    block = re.split(r"^## ", block, maxsplit=1, flags=re.M)[0] if "\n## " in block else block
    out: dict = {}
    for key in ("commit", "branch", "repo", "machine", "where"):
        m = re.search(rf"^[-*\s]*{key}:\s*(.+?)\s*$", block, re.M)
        if m:
            out[key] = m.group(1)
    where = out.get("where", "")
    paren = re.search(r"\(branch ([^,)\s]+)", where)
    if paren and not out.get("branch"):
        out["branch"] = paren.group(1)
    for w in ("local only", "parked", "pushed"):
        if where.startswith(w):
            out["where"] = w
            break
    if out.get("branch"):  # a hand-written record quotes it and adds the worktree after
        out["branch"] = out["branch"].split()[0].strip("`*,")
    if out.get("branch") in ("detached", "HEAD", ""):
        out.pop("branch", None)
    # both of the house's words for an empty hand: `none …` and the core's own `nothing committed`
    out["has_commit"] = bool(out.get("commit")) and not out.get("commit", "").lstrip("`*").startswith(("none", "nothing"))
    return out


def slug_of(repo: str) -> str:
    if not repo or not Path(repo).is_dir():
        return ""
    rc, url = run(["git", "-C", repo, "remote", "get-url", "origin"], timeout=10)
    if rc != 0:
        return ""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import forge_road
    return forge_road.parse_url(url)[1]


def pr_for(repo: str, branch: str) -> tuple[str, str] | None:
    """(state, url) of the PR that carries the branch: OPEN or MERGED first; ("", "") when none does; None unread."""
    slug = slug_of(repo)
    if not slug or not branch:
        return None
    rc, out = run([GH, "pr", "list", "-R", slug, "--head", branch, "--state", "all", "--limit", "10",
                   "--json", "state,url"])
    if rc != 0:
        return None
    try:
        rows = json.loads(out or "[]")
    except ValueError:
        return None
    for want in ("MERGED", "OPEN"):
        for r in rows:
            if r.get("state") == want:
                return want, r.get("url", "")
    return "", ""


def pr_state(url: str) -> str | None:
    rc, out = run([GH, "pr", "view", url, "--json", "state", "-q", ".state"])
    return out.strip() if rc == 0 and out.strip() else None


def on_default_branch(repo: str, branch: str, commit: str) -> bool:
    """True when the record's branch is origin's default branch and origin already holds the record's commit: work
    pushed straight there needs no pull request, and none can be opened for it."""
    m = re.match(r"[`*]*([0-9a-f]{7,40})\b", commit)
    if not m or not branch or not Path(repo or "/nonexistent").is_dir():
        return False
    rc, head = run(["git", "-C", repo, "symbolic-ref", "-q", "refs/remotes/origin/HEAD"], timeout=10)
    default = head.rsplit("/", 1)[-1] if rc == 0 and head else ""
    if branch not in ((default,) if default else ("main", "master")):
        return False
    return run(["git", "-C", repo, "merge-base", "--is-ancestor", m.group(1), f"refs/remotes/origin/{branch}"],
               timeout=10)[0] == 0


def refused_record(state: Path, errand: str) -> dict:
    p = state / "landing" / "refused" / f"{errand}.json"
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def meta_of(state: Path, errand: str) -> dict:
    try:
        text = (state / f"{errand}.meta").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return {}
    return dict(line.split("=", 1) for line in text.splitlines() if "=" in line)


def git_work(meta: dict, errand: str) -> dict:
    """The errand's branch as git holds it: what a report with no Record block cannot say. {} when there is no
    branch of its own or nothing on it that the base lacks. A scout (a judge) has no branch to land."""
    repo = meta.get("project", "")
    if meta.get("kind") == "scout" or not repo or not Path(repo).is_dir():
        return {}

    def git(*args: str, at: str = repo) -> tuple[int, str]:
        return run(["git", "-C", at, *args], timeout=10)

    branch = f"eindri/{errand}"
    if git("rev-parse", "-q", "--verify", f"refs/heads/{branch}")[0] != 0:
        tree = meta.get("worktree", "")
        branch = git("branch", "--show-current", at=tree)[1] if Path(tree).is_dir() else ""
        if branch in ("", "main", "master"):
            return {}
    for base in ("refs/remotes/origin/HEAD", "refs/remotes/origin/main", "refs/remotes/origin/master", "main"):
        rc, out = git("cherry", base, f"refs/heads/{branch}")
        if rc == 0:
            break
    else:
        return {}
    if not any(line.startswith("+") for line in out.splitlines()):
        return {}
    rc, local = git("rev-list", "--count", f"refs/heads/{branch}", "--not", "--remotes")
    return {"branch": branch, "repo": repo, "where": "local only" if rc != 0 or local != "0" else "pushed"}


def owed_for(state: Path, errand: str, check: bool = True, hint: str = "") -> dict | None:
    """The errand's owed row, or None when its work is landed or there is nothing to land."""
    shelf = state / "eindri-reports" / f"{errand}.md"
    try:
        text = shelf.read_text(encoding="utf-8", errors="replace")
    except OSError:
        text = ""
    try:
        status = (state / f"{errand}.status").read_text(encoding="utf-8", errors="replace")
    except OSError:
        status = ""
    rec = record(text)
    meta = meta_of(state, errand)
    if meta.get("kind") == "scout":  # a judge's record names the head it judged, not work to land (#1084)
        rec = {}
    refused = refused_record(state, errand)
    said_refused = bool(REFUSED.search(hint) or REFUSED.search(text.split("\n", 1)[0]))
    branch = rec.get("branch") or refused.get("branch", "")
    if not branch and said_refused:
        m = BRANCH_IN_TEXT.search(hint) or BRANCH_IN_TEXT.search(text)
        branch = m.group(1).rstrip(".,;") if m else ""
    repo = rec.get("repo") or refused.get("repo", "")
    work = git_work(meta, errand) if not (rec.get("has_commit") and branch and repo) else {}
    branch, repo = branch or work.get("branch", ""), repo or work.get("repo", "")
    if not Path(repo or "/nonexistent").is_dir():  # a removed worktree: its project still knows the remote
        repo = meta.get("project", "") or repo
    # a pull request named in the line, the shelf or the status (the gather writes `done: shipped in PR <url>`)
    urls = PR_URL.findall(hint) + PR_URL.findall(status) + PR_URL.findall(text)
    if urls:
        if not check:
            return None
        for url in dict.fromkeys(urls):
            if pr_state(url) in ("OPEN", "MERGED"):
                return None
    if not rec.get("has_commit") and not work and not refused and not said_refused:
        return None                                    # nothing was committed: a report, not work to land
    if not refused and not said_refused and on_default_branch(repo, branch, rec.get("commit", "")):
        return None                                    # already on origin's default branch: it is landed
    if check and branch and repo:
        found = pr_for(repo, branch)
        if found and found[0] in ("OPEN", "MERGED"):
            return None
    else:
        found = None
    where = rec.get("where", "") or work.get("where", "")
    if refused or said_refused:
        why = "push refused" + (f": {refused['why']}" if refused.get("why") else "")
    elif work and check and found is None and slug_of(repo):
        why = "PR state unread"    # a merged branch is often deleted on the remote: git alone cannot say
    elif where == "local only":
        why = "unpushed: its commits are on no remote"
    elif where == "parked":
        why = "parked, no PR"
    elif check and found is None:
        why = "pushed, PR state unread"
    else:
        why = "pushed, no PR"
    return {"errand": errand, "branch": branch, "repo": repo, "machine": rec.get("machine", ""), "why": why,
            "action": f"bin/forge/gather.sh {errand}"}


# ── the verbs ─────────────────────────────────────────────────────────────────────────────────────────────────────
def cmd_owed(args: list[str]) -> int:
    errand, state, check, hint, i = "", "", True, "", 0
    while i < len(args):
        a = args[i]
        if a in ("--state", "--hint") and i + 1 < len(args):
            state, hint = (args[i + 1], hint) if a == "--state" else (state, args[i + 1])
            i += 2
            continue
        if a == "--no-check":
            check = False
        elif a.startswith("-"):
            print(f"landing: unknown flag {a}", file=sys.stderr)
            return 2
        else:
            errand = a
        i += 1
    if not errand:
        print("usage: landing_owed.py owed <errand> [--state DIR] [--no-check]", file=sys.stderr)
        return 2
    row = owed_for(helm_state(state), errand, check, hint)
    if row:
        print(json.dumps(row, ensure_ascii=False))
        return 3
    return 0


def cmd_refused(args: list[str]) -> int:
    opts = {"--branch": "", "--repo": "", "--why": "", "--state": ""}
    i = 0
    while i < len(args):
        if args[i] in opts and i + 1 < len(args):
            opts[args[i]] = args[i + 1]
            i += 2
            continue
        print(f"landing: unknown argument {args[i]}", file=sys.stderr)
        return 2
    branch = opts["--branch"].removeprefix("refs/heads/")
    if not branch:
        print("usage: landing_owed.py refused --branch B [--repo DIR] [--why TEXT]", file=sys.stderr)
        return 2
    repo = opts["--repo"] or os.getcwd()
    rc, top = run(["git", "-C", repo, "rev-parse", "--show-toplevel"], timeout=10)
    repo = top if rc == 0 and top else repo
    rc, tip = run(["git", "-C", repo, "rev-parse", "--verify", "-q", f"refs/heads/{branch}"], timeout=10)
    tip = tip if rc == 0 else ""
    errand = branch.split("/", 1)[1] if "/" in branch else branch
    why = " ".join(opts["--why"].split())[:200]
    try:
        state = helm_state(opts["--state"])
    except SystemExit as exc:
        print(str(exc), file=sys.stderr)
        return 0
    d = state / "landing" / "refused"
    d.mkdir(parents=True, exist_ok=True)
    rec_path = d / f"{errand}.json"
    old = {}
    try:
        old = json.loads(rec_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        pass
    row = {"errand": errand, "branch": branch, "repo": repo, "tip": tip, "why": why,
           "machine": socket.gethostname().split(".")[0], "ts": int(time.time())}
    rec_path.write_text(json.dumps(row, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"PUSH REFUSED: {branch}{(' at ' + tip[:12]) if tip else ''} — {why or 'the pre-push hook refused it'}")
    if old.get("branch") == branch and old.get("tip") == tip and tip:
        print("landing: the arm was already woken for this branch at this tip — not again (plan 404)")
        return 0
    queue_wake(state, f"PUSH REFUSED: {branch}{(' at ' + tip[:12]) if tip else ''} on {row['machine']} — "
                      f"{why or 'the pre-push hook refused it'} — the work is owed, not landed: fix the ward's finding "
                      f"and push from {repo}, or gather it: bin/forge/gather.sh {errand}")
    print(f"landing: the arm is woken with the branch {branch}")
    return 0


def cmd_first_line(args: list[str]) -> int:
    """`first-line <errand> [--state DIR]`: the line a report must open with when its push was refused and the branch
    has not reached the remote since (plan 410 A2). Prints it and exits 0; exits 1 when nothing is refused."""
    if not args:
        print("usage: landing_owed.py first-line <errand> [--state DIR]", file=sys.stderr)
        return 2
    errand, state = args[0], (args[2] if len(args) > 2 and args[1] == "--state" else "")
    seen = []
    for st in dict.fromkeys([str(helm_state(state))] + ([os.environ["BROKK_STATE_OVERRIDE"]]
                                                         if os.environ.get("BROKK_STATE_OVERRIDE") else [])):
        rec = refused_record(Path(st), errand)
        if rec:
            seen.append(rec)
    if not seen:
        return 1
    rec = max(seen, key=lambda r: r.get("ts", 0))
    branch, repo = rec.get("branch", ""), rec.get("repo", "")
    if repo and Path(repo).is_dir():
        rc, local = run(["git", "-C", repo, "rev-parse", "-q", "--verify", f"refs/heads/{branch}"], timeout=10)
        rc2, remote = run(["git", "-C", repo, "rev-parse", "-q", "--verify", f"refs/remotes/origin/{branch}"], timeout=10)
        if rc == 0 and rc2 == 0 and local and local == remote:
            return 1                                   # pushed since: the refusal is history, not news
    print(f"PUSH REFUSED: {branch} — {rec.get('why') or 'the pre-push hook refused it'} — the arm lands it")
    return 0


def finished(state: Path, errand: str) -> bool:
    try:
        lines = [l for l in (state / f"{errand}.status").read_text(encoding="utf-8", errors="replace").splitlines() if l.strip()]
    except OSError:
        return False
    return bool(lines) and lines[-1].split(":", 1)[0].strip() in ("done", "unproven", "failed")


def cmd_clock(args: list[str]) -> int:
    state, hours, days, cap, dry, i = "", 24.0, 14.0, 40, False, 0
    while i < len(args):
        a = args[i]
        if a in ("--state", "--hours", "--days", "--max") and i + 1 < len(args):
            v = args[i + 1]
            if a == "--state":
                state = v
            elif a == "--hours":
                hours = float(v)
            elif a == "--days":
                days = float(v)
            else:
                cap = int(v)
            i += 2
            continue
        if a == "--dry-run":
            dry = True
            i += 1
            continue
        print(f"landing: unknown argument {a}", file=sys.stderr)
        return 2
    st = helm_state(state)
    shelves = st / "eindri-reports"
    now = time.time()
    me = socket.gethostname().split(".")[0]
    seen_dir = st / "landing" / "clock"
    # an errand finished when its report was written; one that filed none, when its status last changed
    ends = {p.stem: p.stat().st_mtime for p in st.glob("*.status")}
    ends.update({p.stem: p.stat().st_mtime for p in shelves.glob("*.md")} if shelves.is_dir() else {})
    candidates = []
    for errand, end in sorted(ends.items(), key=lambda kv: kv[1]):
        age = now - end
        if age < hours * 3600 or age > days * 86400:
            continue
        try:
            mark = (seen_dir / errand).read_text(encoding="utf-8").split()
        except OSError:
            mark = []
        # a named errand rings once; a landed one is asked again only when it has finished anew
        if (mark and (mark[0] != "landed" or mark[1:2] == [str(int(end))])) or not finished(st, errand):
            continue
        candidates.append((errand, age))
    named, unread, asked = [], 0, 0

    def branch_mark(row: dict) -> Path | None:
        """One ring per branch: several errands may stand on the same one."""
        if not row["branch"]:
            return None
        return seen_dir / "branches" / hashlib.sha1(f"{row['repo']}\n{row['branch']}".encode()).hexdigest()

    for errand, age in candidates:
        if asked >= cap:
            break
        asked += 1
        row = owed_for(st, errand, check=True)
        if not row:
            if not dry:  # asked once: a landed errand must not eat the GitHub budget and starve the next
                seen_dir.mkdir(parents=True, exist_ok=True)
                (seen_dir / errand).write_text(f"landed {int(ends[errand])}\n", encoding="utf-8")
            continue
        if row["machine"] and row["machine"] != me and not Path(row["repo"] or "/nonexistent").is_dir():
            continue                                   # another seat's errand: that seat's clock names it
        if row["why"].endswith("PR state unread"):
            unread += 1                                # never named on a question nobody answered; next run asks again
            continue
        mark = branch_mark(row)
        if mark and mark.exists():
            if not dry:
                seen_dir.mkdir(parents=True, exist_ok=True)
                (seen_dir / errand).write_text(f"{int(now)} {row['branch']} branch already named\n", encoding="utf-8")
            continue
        if mark and any(branch_mark(r) == mark for r, _ in named):
            continue
        named.append((row, age))
    print(f"landing-clock[{len(named)}]{{errand,branch,age_h,why,action}}:")
    for row, age in named:
        print(f'  "{row["errand"]}","{row["branch"] or "-"}",{int(age // 3600)},"{row["why"]}","{row["action"]}"')
    if unread:
        print(f"landing: {unread} errand(s) whose PR state GitHub did not answer — asked again on the next run", file=sys.stderr)
    if not named or dry:
        return 0
    seen_dir.mkdir(parents=True, exist_ok=True)
    for row, _ in named:
        (seen_dir / row["errand"]).write_text(f"{int(now)} {row['branch']} {row['why']}\n", encoding="utf-8")
        mark = branch_mark(row)
        if mark:
            mark.parent.mkdir(parents=True, exist_ok=True)
            mark.write_text(f"{int(now)} {row['errand']}\n", encoding="utf-8")
    parts = [f"{r['errand']} ({r['branch'] or 'no branch'}, {r['why']}): {r['action']}" for r, _ in named[:6]]
    more = f" … and {len(named) - 6} more: python3 bin/forge/landing_owed.py clock --dry-run" if len(named) > 6 else ""
    queue_wake(st, f"LANDING: {len(named)} finished errand(s) with no pull request after {int(hours)}h — "
                   + " · ".join(parts) + more + " — each is named once (plan 410 A3)")
    return 0


def main(argv: list[str]) -> int:
    if not argv:
        print("usage: landing_owed.py owed|refused|clock … (--help)", file=sys.stderr)
        return 2
    verbs = {"owed": cmd_owed, "refused": cmd_refused, "first-line": cmd_first_line, "clock": cmd_clock}
    if argv[0] not in verbs:
        print(f"landing: unknown verb {argv[0]} (owed · refused · first-line · clock)", file=sys.stderr)
        return 2
    return verbs[argv[0]](argv[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
