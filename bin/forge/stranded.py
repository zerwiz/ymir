#!/usr/bin/env python3
"""stranded.py — the delivery keeper's eye and hand on work that never reached a remote.

Sága's landing rows measure one checkout and its branches. Work also strands where they
do not look: in the other clones the errand records name, on a detached HEAD, and in a
worktree that was never committed. This door looks there.

  stranded.py list    [--repo DIR]... [--json]   what is stranded, and where
  stranded.py summary [--repo DIR]...            one line, or nothing
  stranded.py rescue  --into DIR [--apply]       bring stranded COMMITS into DIR as local branches

Which repositories: every `worktree=` and `project=` an errand record names
(`state/*.meta`), plus each --repo. --no-records judges the --repo ones only.

Work still in hand is not stranded: a tip younger than --min-age-hours (default 4) is
not judged, nor is anything in a directory where herdr shows an agent working or blocked.

A commit is stranded when no remote-tracking ref holds it and the remote's default
branch holds no equivalent patch. The judgement uses each clone's own refs as they stand;
nothing is fetched from a remote.

`rescue` only fetches from one local clone into another and creates `stranded/<name>-<sha>`
there, where `bin/forge/gather.sh` can gather it. It never pushes, never commits, never
moves or overwrites a ref, and writes nothing in the source. Uncommitted files are named
and left exactly as they are: committing another worker's tree is a person's decision.

Exit: 0 nothing stranded (or rescued) · 1 a fault · 2 usage · 3 stranded work stands.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BOUND = int(os.environ.get("YMIR_STRANDED_BOUND", "12") or 12)


def git(repo: str, *args: str) -> tuple[int, str]:
    try:
        done = subprocess.run(
            ["git", "--no-optional-locks", "-C", repo, *args],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=BOUND,
        )
    except (OSError, subprocess.TimeoutExpired):
        return 124, ""
    return done.returncode, done.stdout.rstrip("\n")


def state_dir() -> Path | None:
    sys.path.insert(0, str(ROOT / "src"))
    try:
        from ymir_runtime import paths

        # The errand records are the HOUSE's. A worker seat points BROKK_STATE_OVERRIDE at
        # its own harness state, which holds none of them (as eindri-liveness.sh says).
        env = {k: v for k, v in os.environ.items() if k != "BROKK_STATE_OVERRIDE"}
        return Path(paths.resolve(env).state)
    except Exception as exc:  # noqa: BLE001 - an unresolved home is said, never guessed
        print(f"stranded: the state dir is unresolved: {exc}", file=sys.stderr)
        return None


def recorded_dirs(state: Path) -> list[str]:
    found: list[str] = []
    for meta in sorted(state.glob("*.meta")):
        try:
            text = meta.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line in text.splitlines():
            key, sep, value = line.partition("=")
            if sep and key in ("worktree", "project") and value:
                found.append(value)
    return found


def clones(candidates: list[str]) -> list[str]:
    """One directory per git common dir; a path that is gone or not a repository is skipped."""
    seen: dict[str, str] = {}
    for path in candidates:
        if not os.path.isdir(path):
            continue
        rc, common = git(path, "rev-parse", "--path-format=absolute", "--git-common-dir")
        if rc == 0 and common:
            seen.setdefault(os.path.realpath(common), path)
    return list(seen.values())


def live_dirs() -> set[str]:
    """Where an agent is working or blocked now; empty when herdr cannot answer."""
    try:
        done = subprocess.run(["herdr", "agent", "list"], capture_output=True, text=True, timeout=BOUND)
        data = json.loads(done.stdout)
        return {
            os.path.realpath(agent[key])
            for agent in data.get("result", data)["agents"]
            if agent.get("agent_status") in ("working", "blocked")
            for key in ("cwd", "foreground_cwd")
            if agent.get(key)
        }
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError, AttributeError):
        return set()


def young(repo: str, sha: str, min_age_hours: float) -> bool:
    rc, text = git(repo, "log", "-1", "--format=%ct", sha)
    return rc == 0 and text.isdigit() and time.time() - int(text) < min_age_hours * 3600


def base_ref(repo: str) -> str:
    rc, text = git(repo, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD")
    if rc == 0 and text:
        return text
    for candidate in ("origin/main", "origin/master"):
        if git(repo, "rev-parse", "--verify", "-q", f"refs/remotes/{candidate}")[0] == 0:
            return candidate
    return ""


def unlanded(repo: str, tip: str, base: str) -> list[str] | None:
    """Commits of `tip` on no remote and not patch-equal to one on `base`; None = unread."""
    rc, text = git(repo, "rev-list", tip, "--not", "--remotes")
    if rc != 0:
        return None
    commits = text.split()
    if not commits or not base:
        return commits
    rc, cherry = git(repo, "cherry", base, tip)
    if rc != 0:
        return commits
    landed = {line[2:] for line in cherry.splitlines() if line.startswith("- ")}
    return [sha for sha in commits if sha not in landed]


def worktrees(repo: str) -> list[dict[str, str]]:
    rc, text = git(repo, "worktree", "list", "--porcelain")
    if rc != 0:
        return []
    found: list[dict[str, str]] = []
    for line in text.splitlines():
        key, _, value = line.partition(" ")
        if key == "worktree":
            found.append({"path": value})
        elif found and key in ("HEAD", "branch"):
            found[-1][key.lower()] = value.removeprefix("refs/heads/")
        elif found and key == "bare":
            found[-1]["bare"] = "1"
    return found


def scan(repos: list[str], min_age_hours: float = 4, live: set[str] | None = None) -> tuple[list[dict], list[str]]:
    live = live or set()
    rows: list[dict] = []
    unread: list[str] = []
    for repo in repos:
        remote = git(repo, "remote")[1]
        if not remote:
            continue  # a repository with no remote has nowhere to strand work from
        base = base_ref(repo)
        checked_out: set[str] = set()
        tips: list[tuple[str, str, str, str]] = []  # name, source dir, ref to fetch, sha
        trees = worktrees(repo)
        for index, tree in enumerate(trees):
            path, head = tree["path"], tree.get("head", "")
            branch = tree.get("branch", "")
            if branch:
                checked_out.add(branch)
            if tree.get("bare") or not head or not os.path.isdir(path) or os.path.realpath(path) in live:
                continue
            name = os.path.basename(path)
            tips.append((branch or name, path, "HEAD", head))
            if index == 0:
                continue  # the main checkout's loose files are its owner's own desk
            rc, status = git(path, "status", "--porcelain")
            if rc != 0:
                unread.append(path)
            elif status:
                rows.append(
                    {"kind": "uncommitted", "name": name, "where": path, "count": len(status.splitlines()),
                     "branch": branch or "detached"}
                )
        rc, refs = git(repo, "for-each-ref", "--format=%(refname:short) %(objectname)", "refs/heads")
        for line in refs.splitlines() if rc == 0 else []:
            branch, _, sha = line.partition(" ")
            if branch not in checked_out:
                tips.append((branch, repo, f"refs/heads/{branch}", sha))
        done: set[str] = set()
        for name, source, ref, sha in tips:
            if sha in done:
                continue
            done.add(sha)
            if young(source, sha, min_age_hours):
                continue
            commits = unlanded(repo, sha, base)
            if commits is None:
                unread.append(f"{source} {ref}")
            elif commits:
                rows.append(
                    {"kind": "commits", "name": name, "where": source, "count": len(commits), "sha": sha,
                     "ref": ref, "subject": git(repo, "log", "-1", "--format=%s", sha)[1]}
                )
    return rows, unread


def rescue_branch(row: dict) -> str:
    name = re.sub(r"[^A-Za-z0-9._-]+", "-", row["name"]).strip("-.") or "work"
    return f"stranded/{name}-{row['sha'][:9]}"


def rescue(rows: list[dict], into: str, apply: bool) -> int:
    if git(into, "rev-parse", "--git-dir")[0] != 0:
        print(f"stranded: --into {into} is not a git repository", file=sys.stderr)
        return 1
    failed = 0
    for row in rows:
        if row["kind"] != "commits":
            print(f"left      {row['name']}: {row['count']} uncommitted path(s) in {row['where']}")
            continue
        branch = rescue_branch(row)
        if git(into, "rev-parse", "--verify", "-q", f"refs/heads/{branch}")[0] == 0:
            print(f"held      {branch} already stands in {into}")
            continue
        base = base_ref(into)
        have = git(into, "cat-file", "-e", f"{row['sha']}^{{commit}}")[0] == 0
        if have and base and unlanded(into, row["sha"], base) == []:
            print(f"landed    {row['name']} {row['sha'][:9]}: {into} already holds it")
            continue
        if not apply:
            print(f"would     {branch} <- {row['where']} {row['ref']} ({row['count']} commit(s))")
            continue
        rc, _ = git(into, "fetch", "--quiet", "--no-tags", row["where"], f"{row['ref']}:refs/heads/{branch}")
        if rc != 0 or git(into, "rev-parse", f"refs/heads/{branch}")[1] != row["sha"]:
            print(f"FAILED    {branch}: the fetch from {row['where']} did not give {row['sha'][:9]}")
            failed += 1
            continue
        print(f"rescued   {branch} — gather it: bin/forge/gather.sh {branch}")
    return 1 if failed else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="stranded.py", description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("list", "summary", "rescue"))
    parser.add_argument("--repo", action="append", default=[])
    parser.add_argument("--no-records", action="store_true")
    parser.add_argument("--into", default="")
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--min-age-hours", type=float, default=4)
    args = parser.parse_args(argv)
    if args.action == "rescue" and not args.into:
        parser.error("rescue needs --into DIR")

    candidates = list(args.repo)
    if not args.no_records:
        state = state_dir()
        if state is None:
            return 1
        candidates += recorded_dirs(state)
    rows, unread = scan(clones(candidates), args.min_age_hours, live_dirs())
    committed = [r for r in rows if r["kind"] == "commits"]
    loose = [r for r in rows if r["kind"] == "uncommitted"]

    if args.action == "rescue":
        return rescue(rows, args.into, args.apply)
    if args.action == "summary":
        if rows or unread:
            parts = []
            if committed:
                parts.append(f"{len(committed)} tip(s) hold commits on no remote")
            if loose:
                parts.append(f"{len(loose)} worktree(s) hold uncommitted files")
            if unread:
                parts.append(f"{len(unread)} could not be read")
            print(", ".join(parts))
    elif args.json:
        print(json.dumps({"stranded": rows, "unread": unread}, indent=2))
    else:
        print(f"stranded[{len(rows)}]{{kind,name,count,where,detail}}:")
        for r in rows:
            detail = f"{r['sha'][:9]} {r['subject']}" if r["kind"] == "commits" else r["branch"]
            print(f'  "{r["kind"]}","{r["name"]}",{r["count"]},"{r["where"]}","{detail.replace(chr(34), chr(39))}"')
        for item in unread:
            print(f"unread: {item}")
    return 3 if rows else 0


if __name__ == "__main__":
    sys.exit(main())
