"""Kill a worker's pane: the helm is woken exactly once, naming the errand (queue row 1.10).

The real arm runs, under the PATH its systemd unit gives it, with herdr where herdr installs
itself (~/.local/bin). Its delivery slot already holds a line nobody carried out.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

from ymir_runtime import proc, watch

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

    def test_a_seat_just_past_the_launch_grace_wakes_once(self) -> None:
        self.one_wake(time.time() - 120)

    def test_the_shipped_unit_can_find_herdr(self) -> None:
        line = next(ln for ln in UNIT.read_text().splitlines() if ln.startswith("Environment=PATH="))
        self.assertIn("%h/.local/bin", line.split("=", 2)[2].split(os.pathsep))


class DeadPaneRulesTest(unittest.TestCase):
    """The arm's dead-pane judgement, with a herdr that lists nobody and no subprocess for it."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.state = self.tmp / "state"
        self.state.mkdir()
        self.worktree = self.tmp / "wt"
        self.worktree.mkdir()
        self.now = time.time()
        self.paths = watch.arm_paths(
            {"HOME": str(self.tmp), "YMIR_HOME": str(self.tmp / "home"), "BROKK_STATE_OVERRIDE": str(self.state)}
        )
        self.queue_refuses = False

    def seat(self, age: float = 3600) -> None:
        (self.state / "probe.meta").write_text(
            f"id=probe\nbackend=herdr\nwindow=wX:p1\nworktree={self.worktree}\nlaunched={int(self.now - age)}\n"
        )
        (self.state / "probe.status").write_text("working: busy\n")

    def runner(self, argv, **kwargs):
        if argv[0] == "herdr":
            return proc.Completed(argv, 0, '{"result":{"agents":[]}}', "")
        if argv[0] == "bash" and self.queue_refuses:
            return proc.Completed(argv, 1, "", "no space left")
        return proc.run(argv, **kwargs)

    def judge(self, now: float | None = None) -> str:
        return watch.errand_wake(self.paths, runner=self.runner, now=now or self.now, dead_only=True)

    def wakes(self) -> list[str]:
        try:
            return [ln for ln in (self.state / ".wake-queue").read_text().splitlines() if "probe" in ln]
        except OSError:
            return []

    def test_a_seat_inside_the_launch_grace_is_not_dead_yet(self) -> None:
        self.seat(age=watch.LAUNCH_SETTLE_SECONDS / 2)
        self.assertEqual(self.judge(), "")
        self.assertIn("probe", self.judge(self.now + watch.LAUNCH_SETTLE_SECONDS))

    def test_a_seat_that_filed_its_report_is_not_dead(self) -> None:
        self.seat()
        (self.state / "eindri-reports").mkdir()
        (self.state / "eindri-reports" / "probe.md").write_text("done\n")
        self.assertEqual(self.judge(), "")

    @unittest.skipUnless(Path("/proc/self/comm").exists(), "needs /proc")
    def test_a_seat_with_a_harness_still_in_its_worktree_is_not_dead(self) -> None:
        self.seat()
        child = subprocess.Popen(
            [sys.executable, "-c", "import time; open('/proc/self/comm','w').write('pi'); print(flush=True); time.sleep(60)"],
            cwd=self.worktree, stdout=subprocess.PIPE,
        )
        self.addCleanup(child.wait)
        self.addCleanup(child.stdout.close)
        self.addCleanup(child.kill)
        child.stdout.readline()
        self.assertEqual(self.judge(), "")

    def test_a_refused_queue_write_is_said_again_next_cycle(self) -> None:
        self.seat()
        self.queue_refuses = True
        self.assertFalse(watch.wake_dead_panes(self.paths, runner=self.runner, now=self.now))
        self.assertFalse((self.state / "eindri-delivered" / "probe.dead-woke").exists())
        self.queue_refuses = False
        self.assertTrue(watch.wake_dead_panes(self.paths, runner=self.runner, now=self.now))
        self.assertTrue(watch.wake_dead_panes(self.paths, runner=self.runner, now=self.now))
        self.assertEqual(len(self.wakes()), 1, self.wakes())

    def test_a_death_the_arm_woke_for_still_reaches_the_well(self) -> None:
        self.seat()
        self.assertTrue(watch.wake_dead_panes(self.paths, runner=self.runner, now=self.now))
        # a copy of the doors with a well that only writes down what it is told
        for shelf in ("agents", "seat", "time", "vault"):
            shutil.copytree(CODE_ROOT / "bin" / shelf, self.tmp / "tree" / "bin" / shelf)
        well = self.tmp / "tree" / "bin" / "records" / "mimir.sh"
        well.parent.mkdir()
        heard = self.tmp / "heard"
        well.write_text(f'#!/bin/sh\nprintf "%s\\n" "$*" >>"{heard}"\n')
        well.chmod(0o755)
        herdr = self.tmp / "stub" / "herdr"
        herdr.parent.mkdir()
        herdr.write_text(NO_AGENTS)
        herdr.chmod(0o755)
        env = {
            "HOME": str(self.tmp), "PATH": f"{herdr.parent}:{INSTALLED_PATH}", "YMIR_HOME": str(self.tmp / "home"),
            "YMIR_STATE_DIR": str(self.state), "YMIR_LIVENESS_GRACE_MIN": "0",
        }
        liveness = self.tmp / "tree" / "bin" / "agents" / "eindri-liveness.sh"
        subprocess.run(["bash", str(liveness), "sweep", "probe"], env=env, cwd=self.tmp, capture_output=True, timeout=120)
        self.assertIn("probe abandoned", heard.read_text() if heard.exists() else "")
        self.assertEqual(len(self.wakes()), 1, self.wakes())


if __name__ == "__main__":
    unittest.main()
