#!/usr/bin/env python3
# card:
#   id: delivery-queue
#   does: every open pull request across the fleet's repositories with its state, and every stranded branch with a recommendation
#   when: open pull requests everywhere; which PRs wait for me; PR queue across repos; stale branches; branches with no PR
#   run: bin/forge/delivery-queue.sh prs
#   effect: read, network
#   test: bin/forge/tests/test_delivery_queue.sh
# end card
"""delivery-queue — the delivery keeper's two read-only views (plan 391, phases 1 and 4).

    delivery-queue.sh prs [--json]                 every open PR in every repository the registry names
    delivery-queue.sh branches [--repo <path>] [--days N] [--json]
                                                   every pushed branch with no open PR, and what to do with it

PR STATES (from GitHub's own fields, never guessed):
    draft · conflicting · red (a required check failed) · pending (a check still runs) · held (a `hold` label)
    · green (every check passed, mergeable) — `green` is the one that waits on its merger, and the row says who
      merges it (the project's `handling.delivery`, else "the operator").

BRANCH RECOMMENDATIONS (one each, never acted on):
    delete — merged: every commit is already on the default branch
    delete or reopen — its PR was closed without merging
    gather — commits not on the default branch, moved within N days (default 14)
    ask — older than N days with unmerged commits: the operator decides

The repositories come from the operator's registry (`hodd/identity/projects.yaml`, a `git:` block per project); no
repository is named in this file. Exit: 0 · 1 the registry cannot be read · 2 usage.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import forge_road

ROOT = Path(__file__).resolve().parents[2]


def registry() -> list[dict]:
    path = os.environ.get("PROJECTS_YAML")
    if not path:
        r = subprocess.run(["bash", "-c", f". '{ROOT}/bin/vault/hoard-lib.sh' && ymir_home_root H && printf %s \"$H\""],
                           capture_output=True, text=True)
        path = str(Path(r.stdout.strip() or ".") / "hodd" / "identity" / "projects.yaml")
    try:
        import yaml  # noqa: PLC0415
        doc = yaml.safe_load(Path(path).read_text(encoding="utf-8")) or {}
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(f"delivery-queue: the registry could not be read ({path}): {exc}") from None
    return [p for p in (doc.get("projects") or []) if isinstance(p, dict)]


def operator_login() -> str:
    login = os.environ.get("YMIR_OPERATOR_GITHUB", "").strip()
    if login:
        return login
    r = subprocess.run(["gh", "api", "user", "-q", ".login"], capture_output=True, text=True, timeout=30)
    return r.stdout.strip() if r.returncode == 0 else ""


def repos() -> list[tuple[str, str]]:
    """(owner/repo, merger) for every KEPT project with a GitHub git block, de-duplicated.

    Kept, as the judge's merge door reads it: the repository is the operator's own login, or its row says
    `git.keep: true`. An upstream the house only tracks is not the keeper's queue."""
    seen: dict[str, str] = {}
    login = operator_login().lower()
    for p in registry():
        g = p.get("git") or {}
        host = g.get("host") or "github.com"
        if (host != "github.com" and not forge_road.forge_for(host)) or not g.get("owner") or not g.get("repo"):
            continue
        if str(g.get("owner")).lower() != login and g.get("keep") is not True:
            continue
        slug = f"{g['owner']}/{g['repo']}"
        delivery = ((p.get("handling") or {}).get("delivery") or {})
        merger = delivery.get("merger") or delivery.get("who") if isinstance(delivery, dict) else str(delivery)
        seen.setdefault(slug, str(merger or "the operator"))
    return sorted(seen.items())


def gh_json(args: list[str]) -> list | dict | None:
    r = subprocess.run(["gh", *args], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        return None
    try:
        return json.loads(r.stdout or "null")
    except ValueError:
        return None


def pr_state(pr: dict) -> str:
    if pr.get("isDraft"):
        return "draft"
    if any((lb.get("name") or "").lower() == "hold" for lb in pr.get("labels") or []):
        return "held"
    if pr.get("mergeable") == "CONFLICTING":
        return "conflicting"
    checks = pr.get("statusCheckRollup") or []
    concl = [str(c.get("conclusion") or c.get("state") or "").upper() for c in checks]
    if any(c in ("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED") for c in concl):
        return "red"
    if any(c in ("", "PENDING", "EXPECTED", "IN_PROGRESS", "QUEUED") for c in concl):
        return "pending"
    return "green"


def cmd_prs(as_json: bool) -> int:
    rows, unread = [], []
    fields = "number,title,headRefName,isDraft,labels,mergeable,statusCheckRollup,updatedAt,url"
    for slug, merger in repos():
        prs = gh_json(["pr", "list", "--repo", slug, "--state", "open", "--limit", "100", "--json", fields])
        if prs is None:
            unread.append(slug)
            continue
        for pr in prs:
            state = pr_state(pr)
            rows.append({"repo": slug, "pr": pr["number"], "state": state, "waits_on": merger if state == "green" else
                         {"red": "a fix", "conflicting": "a rebase", "pending": "its checks", "draft": "its author",
                          "held": "the hold to lift"}[state],
                         "title": (pr.get("title") or "")[:80], "updated": (pr.get("updatedAt") or "")[:10]})
    order = {"green": 0, "red": 1, "conflicting": 2, "pending": 3, "held": 4, "draft": 5}
    rows.sort(key=lambda r: (order[r["state"]], r["repo"], r["pr"]))
    if as_json:
        print(json.dumps({"prs": rows, "unread": unread}, indent=1))
        return 0
    print(f"prs[{len(rows)}]{{repo,pr,state,waits_on,updated,title}}:")
    for r in rows:
        print("  " + ",".join(json.dumps(str(r[k]), ensure_ascii=False) for k in ("repo", "pr", "state", "waits_on", "updated", "title")))
    if unread:
        print(f"unread[{len(unread)}]: " + " ".join(unread) + "  (gh could not list them: no access, or no network)")
    return 0


def git(repo: str, *args: str) -> tuple[int, str]:
    r = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, timeout=120)
    return r.returncode, r.stdout.strip()


def cmd_branches(repo: str, days: int, as_json: bool) -> int:
    rc, default = git(repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    default = default.split("/", 1)[1] if rc == 0 and "/" in default else "main"
    rc, slug = git(repo, "remote", "get-url", "origin")
    slug = forge_road.parse_url(slug)[1] if rc == 0 else ""
    prs = gh_json(["pr", "list", "--repo", slug, "--state", "all", "--limit", "400",
                   "--json", "headRefName,state"]) if slug else None
    pr_of: dict[str, str] = {}
    for pr in prs or []:
        pr_of.setdefault(pr["headRefName"], pr["state"])
    rc, out = git(repo, "for-each-ref", "--format=%(refname:short)\t%(committerdate:unix)", "refs/remotes/origin")
    now = time.time()
    rows = []
    for line in out.splitlines():
        ref, _, stamp = line.partition("\t")
        if "/" not in ref:
            continue  # refs/remotes/origin/HEAD is short-named "origin": the remote's pointer, not a branch
        branch = ref.split("/", 1)[1]
        if branch in (default, "HEAD") or not branch:
            continue
        if pr_of.get(branch) == "OPEN":
            continue
        _, ahead = git(repo, "rev-list", "--count", f"origin/{default}..{ref}")
        age = int((now - int(stamp or 0)) / 86400)
        if ahead in ("0", ""):
            rec = "delete — merged: every commit is on the default branch"
        elif pr_of.get(branch) == "CLOSED":
            rec = "delete or reopen — its PR was closed without merging"
        elif age <= days:
            rec = f"gather — {ahead} commit(s) not on {default}, moved {age} day(s) ago"
        else:
            rec = f"ask — {ahead} commit(s) not on {default}, untouched for {age} days"
        rows.append({"branch": branch, "ahead": ahead, "age_days": age, "pr": pr_of.get(branch, "none"),
                     "recommend": rec})
    rows.sort(key=lambda r: (r["recommend"].split()[0], -int(r["ahead"] or 0)))
    if as_json:
        print(json.dumps({"repo": repo, "default": default, "branches": rows,
                          "prs_read": prs is not None}, indent=1))
        return 0
    print(f"branches[{len(rows)}]{{branch,ahead,age_days,pr,recommend}}:")
    for r in rows:
        print("  " + ",".join(json.dumps(str(r[k]), ensure_ascii=False) for k in ("branch", "ahead", "age_days", "pr", "recommend")))
    if prs is None:
        print("note: GitHub's PR list could not be read, so no branch is known to have an open or closed PR")
    return 0


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if argv else 2
    verb, rest = argv[0], argv[1:]
    as_json = "--json" in rest
    rest = [a for a in rest if a != "--json"]
    if verb == "prs":
        return cmd_prs(as_json)
    if verb == "branches":
        repo, days = str(ROOT), 14
        while rest:
            flag = rest.pop(0)
            if flag == "--repo" and rest:
                repo = rest.pop(0)
            elif flag == "--days" and rest and rest[0].isdigit():
                days = int(rest.pop(0))
            else:
                print(f"delivery-queue: unknown option {flag}", file=sys.stderr)
                return 2
        return cmd_branches(repo, days, as_json)
    print(f"delivery-queue: unknown verb {verb} (prs | branches)", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
