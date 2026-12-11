"""The cd seatbelt judges where a `cd` lands, not the text of the command (the 2026-12-10 audit)."""

from __future__ import annotations

import os
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CHECK = ROOT / "bin" / "gates" / "checks" / "syn-cd-pretool-check.sh"


def judge(command: str) -> int:
    return subprocess.run(["bash", str(CHECK), "--command", command], cwd=ROOT,
                          capture_output=True, text=True, timeout=30).returncode


class CdSeatbeltTest(unittest.TestCase):
    def test_an_honest_command_that_the_old_pattern_refused(self) -> None:
        home = os.path.expanduser("~")
        for command in (f"cd {home}/a/b/../c && ls", "cd src/../bin; ls", 'grep "cd /a/../b" notes.md',
                        "cd /tmp && cat x/../y", "cd .."):
            with self.subTest(command):
                self.assertEqual(judge(command), 0)

    def test_a_cd_that_climbs_out_is_refused(self) -> None:
        for command in ("cd /usr/../etc && ls", "ls; cd /usr/..", "cd " + "../" * 20 + "etc"):
            with self.subTest(command):
                self.assertEqual(judge(command), 2)


if __name__ == "__main__":
    unittest.main()
