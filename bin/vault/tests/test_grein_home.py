#!/usr/bin/env python3
"""A Grein home is laid out whole, keeps its private half in the user's home, and overwrites nothing."""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

DOOR = Path(__file__).resolve().parents[1] / "grein-home.py"


class GreinHomeTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.home = self.tmp / "studio"
        self.private = self.tmp / "private" / "greinar" / "utgard"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def run_door(self, *args: str) -> subprocess.CompletedProcess:
        env = {**os.environ, "YMIR_HOME": str(self.tmp / "private")}
        return subprocess.run([sys.executable, str(DOOR), *args], capture_output=True, text=True, env=env)

    def seed(self, *extra: str) -> subprocess.CompletedProcess:
        return self.run_door("seed", "utgard", "--home", str(self.home), *extra)

    def check(self) -> subprocess.CompletedProcess:
        return self.run_door("check", "utgard", "--home", str(self.home))

    def test_a_dry_seed_writes_nothing(self) -> None:
        done = self.seed()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("would  dir", done.stdout)
        self.assertFalse(self.home.exists())
        self.assertFalse(self.private.exists())

    def test_a_seed_lays_out_both_halves(self) -> None:
        done = self.seed("--apply")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((self.home / "CLAUDE.md").read_text(), "@AGENTS.md\n")
        self.assertIn("## What always goes to the operator", (self.home / "AGENTS.md").read_text())
        for name in ("memory", "state", "inbox"):
            self.assertEqual((self.home / name).resolve(), (self.private / name).resolve())
            self.assertIn(f"/{name}\n", (self.home / ".gitignore").read_text())

    def test_a_new_home_is_whole_but_its_charter_unfilled(self) -> None:
        self.seed("--apply")
        done = self.check()
        self.assertEqual((done.returncode, done.stdout), (3, "unfilled\tAGENTS.md\n"))
        charter = self.home / "AGENTS.md"
        charter.write_text(charter.read_text().replace("(unfilled)", ""))
        self.assertEqual(self.check().returncode, 0)

    def test_nothing_that_stands_is_overwritten(self) -> None:
        (self.home / "state").mkdir(parents=True)
        (self.home / "state" / "kept").write_text("mine")
        (self.home / "AGENTS.md").write_text("my own charter\n")
        done = self.seed("--apply")
        self.assertEqual(done.returncode, 1, "a private folder standing in the public half is a failed seed")
        self.assertIn("not-private\tstate", done.stdout)
        self.assertEqual((self.home / "AGENTS.md").read_text(), "my own charter\n")
        self.assertEqual((self.home / "state" / "kept").read_text(), "mine")

    def test_an_own_gitignore_that_would_publish_the_private_half_is_named(self) -> None:
        self.home.mkdir()
        (self.home / ".gitignore").write_text("/memory\n")
        self.assertIn("not-ignored\tstate", self.seed("--apply").stdout)

    def test_only_a_grein_of_the_law_is_taken(self) -> None:
        self.assertEqual(self.run_door("check", "acme", "--home", str(self.home)).returncode, 2)


if __name__ == "__main__":
    unittest.main()
