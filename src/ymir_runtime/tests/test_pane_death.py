"""Kill a worker's pane: the helm is woken exactly once, naming the errand (queue row 1.10).

The real arm runs, under the PATH its systemd unit gives it, with herdr where herdr installs
itself (~/.local/bin). Its delivery slot already holds a line nobody carried out.
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

CODE_ROOT = Path(__file__).resolve().parents[3]
UNIT = CODE_ROOT / "tools" / "mill" / "systemd" / "ymir-syn-watch.service"
# A unit installed before this repair carries no ~/.local/bin: the arm must find herdr anyway.
INSTALLED_PATH = "/usr/local/bin:/usr/bin:/bin"
NO_AGENTS = '#!/bin/sh\ncase "$1 $2" in "agent list") echo \'{"result":{"agents":[]}}\';; "pane list") echo \'{}\';; esac\n'


class PaneDeathTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.state = self.tmp / "state"
        self.state.mkdir()
        herdr = self.tmp / ".local" / "bin" / "herdr"
        herdr.parent.mkdir(parents=True)
        herdr.write_text(NO_AGENTS)
        herdr.chmod(0o755)

    def seat(self, seat_id: str, launched: float) -> None:
        (self.state / f"{seat_id}.meta").write_text(
            f"id={seat_id}\nbackend=herdr\nwindow=wX:p1\nmode=batch\n"
            f"worktree={self.tmp / 'wt'}\nlaunched={int(launched)}\n"
        )
        (self.state / f"{seat_id}.status").write_text("working: busy\n")

    def wakes(self) -> list[str]:
        try:
            return [ln for ln in (self.state / ".wake-queue").read_text().splitlines() if "probe" in ln]
        except OSError:
            return []

    def run_arm(self, seconds: float) -> None:
        env = {
            "HOME": str(self.tmp), "PATH": INSTALLED_PATH, "YMIR_HOME": str(self.tmp / "home"),
            "YMIR_STATE_DIR": str(self.state), "BROKK_STATE_OVERRIDE": str(self.state),
            "PYTHONPATH": str(CODE_ROOT / "src"), "SYN_WATCH_MODE": "daemon",
            "BROKK_WATCH_POLL_SECONDS": "1", "EINDRI_SLOW_SWEEP_SECONDS": "0",
        }
        arm = subprocess.Popen(
            [sys.executable, "-m", "ymir_runtime", "watch", "run"],
            env=env, cwd=self.tmp, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        try:
            time.sleep(seconds)
        finally:
            arm.terminate()
            arm.wait(timeout=30)

    def one_wake(self, launched: float) -> None:
        self.seat("probe", launched)
        (self.state / ".arm.event").write_text("signal: wake queue\n")  # never carried out
        self.run_arm(8)
        self.assertEqual(len(self.wakes()), 1, self.wakes())
        self.assertIn("probe", self.wakes()[0])

    def test_a_long_running_seat_that_dies_wakes_once(self) -> None:
        self.one_wake(time.time() - 3600)

    def test_a_young_seat_that_dies_wakes_once_without_waiting_out_the_grace(self) -> None:
        self.one_wake(time.time() - 120)

    def test_the_shipped_unit_can_find_herdr(self) -> None:
        line = next(ln for ln in UNIT.read_text().splitlines() if ln.startswith("Environment=PATH="))
        self.assertIn("%h/.local/bin", line.split("=", 2)[2].split(os.pathsep))


if __name__ == "__main__":
    unittest.main()
