#!/usr/bin/env python3
"""claim_check.py — what a reply claims, checked on the artifact before it is passed on (plan 387, phase 1).

    claim_check.py check "<text>"     one line per claim: kind, claim, verdict
    claim_check.py note  "<text>"     the bracketed note to append to a reply ("" when it claims nothing)

A commit is looked for in git (the repository the sender stands in, the runtime tree, and YMIR_CLAIM_REPOS,
colon-separated) and must be on a remote branch. A pull request is asked of `gh`. What cannot be asked is
reported unchecked, never passed. The check marks a message; it never stops one.

Exit (check): 0 every claim borne out, or none made · 1 a claim is not borne out · 3 a claim is unchecked.
Env: YMIR_OFFLINE=1 asks no remote · YMIR_CLAIM_GH names the `gh` to ask.
"""
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# A message is judged only when it says work landed somewhere.
CLAIM_WORDS = re.compile(r"\b(?:commit(?:s|ted)?|pushed|merged|landed|shipped)\b", re.I)
# A bare hex word with a digit and a letter. A hex run inside a path, an id or a longer token is not a commit.
SHA = re.compile(r"(?<![\w/.#-])(?=[0-9a-f]*[0-9])(?=[0-9a-f]*[a-f])[0-9a-f]{7,40}(?![\w/-]|\.\w)")
PR = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/pull/([0-9]+)")
LIMIT = 6
BAD = ("not-found", "local-only")


def git(repo: str, *args: str, timeout: int = 20) -> tuple[int, str]:
    try:
        r = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
    except (OSError, subprocess.TimeoutExpired):
        return 124, ""
    return r.returncode, r.stdout.strip()


def repositories() -> list[str]:
    asked = [os.getcwd(), str(ROOT), *os.environ.get("YMIR_CLAIM_REPOS", "").split(":")]
    found: dict[str, str] = {}
    for path in asked:
        if not path:
            continue
        rc, top = git(path, "rev-parse", "--show-toplevel")
        if rc == 0 and top:
            _, common = git(top, "rev-parse", "--path-format=absolute", "--git-common-dir")
            found.setdefault(common or top, top)
    return list(found.values())


def repo_name(repo: str) -> str:
    """The name a reader may see: the remote's, never a path on this machine."""
    _, url = git(repo, "remote", "get-url", "origin")
    m = re.search(r"([\w.-]+/[\w.-]+?)(?:\.git)?/?$", url)
    return m.group(1) if m and ("://" in url or "@" in url) else Path(repo).name


def look(repo: str, sha: str) -> str:
    if git(repo, "cat-file", "-e", f"{sha}^{{commit}}")[0] != 0:
        return "not-found"
    _, branches = git(repo, "for-each-ref", "--contains", sha, "--count=1", "--format=%(refname)", "refs/remotes/")
    return "on-remote" if branches else "local-only"


def check_commit(sha: str, repos: list[str]) -> tuple[str, str]:
    if not repos:
        return "unchecked", "no git repository to look in"
    seen = {r: look(r, sha) for r in repos}
    unreachable = []
    if "on-remote" not in seen.values() and os.environ.get("YMIR_OFFLINE") != "1":
        for r in repos:  # the remote may be ahead of what this clone last fetched
            if git(r, "remote", "get-url", "origin")[0] != 0:
                continue
            if git(r, "fetch", "--quiet", "--prune", "origin", timeout=40)[0] != 0:
                unreachable.append(repo_name(r))
                continue
            seen[r] = look(r, sha)
    for verdict in ("on-remote", "local-only"):
        for r, v in seen.items():
            if v == verdict:
                where = repo_name(r)
                if verdict == "local-only" and (os.environ.get("YMIR_OFFLINE") == "1" or where in unreachable):
                    return "unchecked", f"in {where}, whose remote was not asked"
                return verdict, f"{'on a remote branch of' if v == 'on-remote' else 'only local in'} {where}"
    names = ", ".join(sorted({repo_name(r) for r in repos}))
    if unreachable or os.environ.get("YMIR_OFFLINE") == "1":
        return "unchecked", f"not in the local copy of {names}, and the remote was not asked"
    return "not-found", f"in none of: {names}"


def check_pr(repo: str, number: str) -> tuple[str, str]:
    gh = os.environ.get("YMIR_CLAIM_GH") or shutil.which("gh")
    if not gh or os.environ.get("YMIR_OFFLINE") == "1":
        return "unchecked", "gh was not asked"
    try:
        r = subprocess.run([gh, "pr", "view", number, "--repo", repo, "--json", "state", "--jq", ".state"],
                           capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return "unchecked", "gh did not answer"
    if r.returncode == 0 and r.stdout.strip():
        return r.stdout.strip().lower(), "asked of GitHub"
    if "could not resolve to a pullrequest" in r.stderr.lower():
        return "not-found", "GitHub has no such pull request"
    return "unchecked", "gh did not answer"


def check(text: str) -> list[tuple[str, str, str, str]]:
    """[(kind, claim, verdict, why)]"""
    rows = []
    if CLAIM_WORDS.search(text):
        shas = list(dict.fromkeys(SHA.findall(PR.sub(" ", text))))
        repos = repositories() if shas else []
        rows += [("commit", s, *check_commit(s, repos)) for s in shas[:LIMIT]]
        rows += [("commit", s, "unchecked", f"only the first {LIMIT} are asked") for s in shas[LIMIT:]]
    prs = list(dict.fromkeys(PR.findall(text)))
    rows += [("pr", f"{r}#{n}", *check_pr(r, n)) for r, n in prs[:LIMIT]]
    return rows


def note(text: str) -> str:
    said = {"on-remote": "on the remote", "local-only": "LOCAL ONLY, not on the remote", "not-found": "NOT FOUND",
            "unchecked": "unchecked"}
    parts = [f"{claim} {said.get(verdict, verdict)}" + (f" ({why})" if verdict in (*BAD, "unchecked") else "")
             for _, claim, verdict, why in check(text)]
    # round brackets only inside: a square bracket would end the stamp a reader parses
    return f"[claims checked by the sending machine: {' · '.join(parts)}]" if parts else ""


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[0] not in ("check", "note"):
        print(__doc__, file=sys.stderr)
        return 2
    text = " ".join(argv[1:])
    if argv[0] == "note":
        print(note(text))
        return 0
    rows = check(text)
    print(f"claim_check[{len(rows)}]{{kind,claim,verdict,why}}:")
    for row in rows:
        print("  " + ",".join(f'"{v}"' for v in row))
    if any(v in BAD for _, _, v, _ in rows):
        return 1
    return 3 if any(v == "unchecked" for _, _, v, _ in rows) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
