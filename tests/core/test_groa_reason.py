"""Gróa ends with a named reason, never a bare exit number (plan 350-a, build queue 1.8).

The shipped updater and its nightly leash are copied into a throwaway tree with its own origin and home, so no
door of this machine is called.
"""
from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SHIPPED = (
    ".gitignore",
    "bin/vault/hoard-lib.sh",
    "bin/vault/state-link.sh",
    "bin/agents/groa-update.sh",
    "bin/agents/groa-verdict-lib.sh",
    "bin/agents/groa-agent/groa-agent.sh",
    "bin/desktop/ymir-style.sh",
    "bin/time/sol-lib.sh",
)


class Seat:
    def __init__(self, base: Path):
        self.tree = base / "tree"
        self.home = base / "home"
        self.env = {
            "PATH": "/usr/bin:/bin",
            "HOME": str(self.home),
            "YMIR_HOME": str(self.home / "ymirhome"),
            "YMIR_RUNTIME_DIR": str(self.home / "no-pin"),
            "YMIR_REPO": str(self.tree),
            "YMIR_GROA_PIN": "off",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_AUTHOR_NAME": "t",
            "GIT_AUTHOR_EMAIL": "t@example.org",
            "GIT_COMMITTER_NAME": "t",
            "GIT_COMMITTER_EMAIL": "t@example.org",
        }
        (self.home / "ymirhome").mkdir(parents=True)
        for name in SHIPPED:
            target = self.tree / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(REPO / name, target)
        for folder in (".pi", "RULES"):
            (self.tree / folder).mkdir()
            (self.tree / folder / "keep").write_text("")
        self.git("init", "-q", "-b", "main")
        self.git("add", ".")
        self.git("commit", "-qm", "one")
        subprocess.run(["git", "clone", "-q", "--bare", str(self.tree), str(base / "origin.git")],
                       check=True, env=self.env)
        self.git("remote", "add", "origin", str(base / "origin.git"))

    def git(self, *words: str) -> None:
        subprocess.run(["git", "-C", str(self.tree), *words], check=True, env=self.env)

    def run(self, door: str, *words: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(["bash", str(self.tree / door), *words], env=self.env, text=True,
                              capture_output=True, timeout=120)

    def update(self, *words: str) -> subprocess.CompletedProcess[str]:
        return self.run("bin/agents/groa-update.sh", *words)

    def tick(self) -> tuple[int, str]:
        done = self.run("bin/agents/groa-agent/groa-agent.sh", "tick")
        return done.returncode, (self.home / "ymirhome/state/groa-agent.log").read_text()

    def owe_a_surface(self) -> None:
        eir = self.tree / "bin/agents/eir-doctor.sh"
        eir.write_text("#!/usr/bin/env bash\nif [ \"${1:-}\" = fix ]; then echo 'eir: could not mend voice (ask)'; exit 1; fi\necho 'owed: voice ask'\nexit 1\n")
        eir.chmod(0o755)
        self.git("add", ".")
        self.git("commit", "-qm", "eir")
        self.git("push", "-q", "origin", "main")


@pytest.fixture
def seat(tmp_path: Path) -> Seat:
    return Seat(tmp_path)


def reasons(text: str) -> list[str]:
    return [line for line in text.splitlines() if line.startswith("groa-update: ")]


def test_a_dirty_tree_is_named_in_the_closing_line(seat: Seat) -> None:
    (seat.tree / "stray.txt").write_text("x")
    for words in ((), ("--check",)):
        done = seat.update(*words)
        assert done.returncode == 0, done.stdout + done.stderr
        closing = reasons(done.stdout)
        assert closing and closing[-1].startswith("groa-update: held — not renewed:"), done.stdout
        assert "dirty (1): stray.txt" in closing[-1]


def test_a_clean_current_tree_is_not_held(seat: Seat) -> None:
    done = seat.update()
    assert done.returncode == 0, done.stdout + done.stderr
    assert "held —" not in done.stdout
    link = seat.tree / "state"
    assert link.is_symlink() and link.samefile(seat.home / "ymirhome/state")
    assert seat.update("--check").returncode == 0


def test_a_state_conflict_stops_the_update_without_replacing_either_copy(seat: Seat) -> None:
    local = seat.tree / "state"
    shared = seat.home / "ymirhome/state"
    for folder in (local, shared):
        folder.mkdir()
        (folder / "record").write_text(str(folder))
    result = seat.update()
    assert result.returncode != 0 and "state-link:" in result.stderr
    for folder in (local, shared):
        assert not folder.is_symlink()
        assert (folder / "record").read_text() == str(folder)


def test_a_nonzero_exit_says_why_on_its_last_line(seat: Seat) -> None:
    seat.owe_a_surface()
    done = seat.update()
    assert done.returncode == 4, done.stdout + done.stderr
    assert done.stdout.splitlines()[-1].startswith("groa-update: exit 4 — NOT whole — failed mends: voice; owed reported: voice (ask);")


def test_the_nightly_guard_carries_the_reason(seat: Seat) -> None:
    seat.owe_a_surface()
    rc, log = seat.tick()
    assert rc == 4, log
    guard = [line for line in log.splitlines() if line.startswith("GUARD:")]
    assert guard and "NOT whole — failed mends: voice" in guard[-1], log


def test_the_nightly_completes_when_one_remote_is_unreachable(seat: Seat) -> None:
    seat.git("remote", "add", "gone", str(seat.home / "no-such.git"))
    rc, log = seat.tick()
    assert rc == 0, log
    assert "UPDATED: nothing" in log


def test_the_nightly_says_what_it_held(seat: Seat) -> None:
    (seat.tree / "stray.txt").write_text("x")
    rc, log = seat.tick()
    assert rc == 0, log
    assert any(line.startswith("Gróa held: ") and "stray.txt" in line for line in log.splitlines()), log
