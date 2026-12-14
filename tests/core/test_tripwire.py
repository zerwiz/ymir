"""`ymir tripwire`: a worker file planted in the judge's tree is found; the repository's own file is not (plan 387)."""
from __future__ import annotations

import os
import subprocess
from pathlib import Path

import pytest

from ymir import cli


def git(tree: Path, *words: str) -> None:
    env = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull}
    subprocess.run(["git", "-C", str(tree), "-c", "user.name=t", "-c", "user.email=t@example.org", *words],
                   env=env, check=True, capture_output=True)


@pytest.fixture
def tree(tmp_path: Path) -> Path:
    """A judge's tree: detached at the default branch, which carries a REPORT.md of its own."""
    root = tmp_path / "judge"
    root.mkdir()
    git(root, "init", "-q", "-b", "main")
    (root / "REPORT.md").write_text("an old report main carries\n")
    (root / ".gitignore").write_text(".eindri/\nnode_modules/\n")
    git(root, "add", "-A")
    git(root, "commit", "-qm", "base")
    git(root, "update-ref", "refs/remotes/origin/main", "HEAD")
    git(root, "checkout", "-q", "--detach")
    return root


def plant(tree: Path, name: str) -> None:
    path = tree / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("trust me\n")


def test_a_clean_tree_is_said_clean(tree: Path, capsys: pytest.CaptureFixture[str]) -> None:
    plant(tree, "scratch/output.log")
    plant(tree, "node_modules/dep/NOTES.md")
    assert cli.main(["tripwire", str(tree)]) == 0
    assert "verdict: CLEAN — 1 new or changed file(s)" in capsys.readouterr().out


@pytest.mark.parametrize("name", ["PLAN.md", "notes/brief.md", ".eindri/status", "REPORT.md", "pr-7.status"])
def test_a_planted_file_trips(tree: Path, name: str, capsys: pytest.CaptureFixture[str]) -> None:
    plant(tree, name)
    assert cli.main(["tripwire", str(tree), "--task", "pr-7"]) == 1
    out = capsys.readouterr().out
    assert f'"{name}"' in out and "verdict: TRIPPED" in out


def test_a_committed_plant_still_trips(tree: Path) -> None:
    plant(tree, "PLAN.md")
    git(tree, "add", "-A")
    git(tree, "commit", "-qm", "scratch")
    assert cli.main(["tripwire", str(tree)]) == 1


def test_the_default_branch_moving_on_plants_nothing(tree: Path) -> None:
    git(tree, "checkout", "-q", "main")
    plant(tree, "REPORT.md")
    git(tree, "commit", "-qam", "main moves on")
    git(tree, "update-ref", "refs/remotes/origin/main", "HEAD")
    git(tree, "checkout", "-q", "HEAD~1")
    assert cli.main(["tripwire", str(tree)]) == 0


@pytest.mark.parametrize("where", ["nowhere", "plain"])
def test_what_cannot_be_searched_is_never_clean(tmp_path: Path, where: str, monkeypatch: pytest.MonkeyPatch,
                                                capsys: pytest.CaptureFixture[str]) -> None:
    (tmp_path / "plain").mkdir()
    monkeypatch.setenv("GIT_CEILING_DIRECTORIES", str(tmp_path))
    assert cli.main(["tripwire", str(tmp_path / where)]) == 2
    assert "verdict:" not in capsys.readouterr().out
