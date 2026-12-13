"""The judge's tripwire (plan 387, requirement 3): a worker file planted in the judge's tree voids the verdict.

A judge grades the result, never the story. Its tree is cut from the default branch, so a worker's report, plan,
notes, brief or status file that the default branch did not put there was planted beside the code it judges. The
repository may carry a file of the same name of its own (a tracked REPORT.md); unchanged, that one is not a plant.

exit 0: `verdict: CLEAN` · exit 1: `verdict: TRIPPED` · exit 2: the tree cannot be searched. A caller reads the
printed verdict as well as the exit: a crash also exits 1, and it has searched nothing.
"""
from __future__ import annotations

import os
import re
from pathlib import Path

from ymir import proc, toon
from ymir.errors import YmirError

# The names the merge door already refuses in a pull request's files, wherever in the tree they stand.
ARTIFACT = re.compile(r"(^|/)(REPORT|PLAN|NOTES|brief)\.md$|(^|/)\.eindri/")
# What a judge's own test run installs: other people's NOTES.md files, not a worker's.
INSTALLED = frozenset({"node_modules", ".venv", "venv", "site-packages"})
DEFAULT_REFS = ("refs/remotes/origin/HEAD", "refs/remotes/origin/main", "refs/remotes/origin/master")


def _git(tree: Path, *words: str) -> proc.Done:
    env = {name: value for name, value in os.environ.items() if name not in ("GIT_DIR", "GIT_WORK_TREE")}
    return proc.run(["git", "-C", str(tree), *words], env=env, timeout=120)


def _names(tree: Path, *words: str) -> list[str]:
    done = _git(tree, *words)
    if done.code != 0:
        raise YmirError(f"git {words[0]} failed in {tree}: {done.err.strip()[:200]}")
    return [name for name in done.out.split("\0") if name]


def _base(tree: Path) -> str:
    """Where the judge's tree left the default branch: what it was given, however far the branch has moved since."""
    for ref in DEFAULT_REFS:
        done = _git(tree, "merge-base", "HEAD", ref)
        if done.code == 0:
            return done.out.strip()
    raise YmirError(f"{tree} shares no history with a default branch of origin; nothing to compare it with")


def search(tree: Path, task: str = "") -> tuple[int, list[str]]:
    """(files looked at, planted files). Untracked, ignored, edited, staged and committed files all count."""
    top = _git(tree, "rev-parse", "--show-toplevel")
    if top.code != 0 or Path(top.out.strip()).resolve() != tree.resolve():
        raise YmirError(f"{tree} is not the root of a git tree")
    found = _names(tree, "ls-files", "-z", "--others")  # no --exclude: an ignored plant is still a plant
    found += _names(tree, "diff", "-z", "--name-only", "--no-renames", "--diff-filter=d", _base(tree), "--")
    seen = sorted({name for name in found if INSTALLED.isdisjoint(name.split("/")[:-1])})
    status = f"{task}.status" if task else None
    return len(seen), [name for name in seen if ARTIFACT.search(name) or name.rsplit("/", 1)[-1] == status]


def run(tree: Path, task: str = "") -> int:
    looked, planted = search(tree, task)
    if planted:
        print(toon.table("tripwire", ("planted",), [(name,) for name in planted]))
        print(f"verdict: TRIPPED — {len(planted)} worker file(s) planted")
        return 1
    print(f"verdict: CLEAN — {looked} new or changed file(s) looked at, no worker file among them")
    return 0
