"""The arm sweeps the handoff shelves when one has moved, else once a minute."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from ymir_runtime import proc, watch

CODE_ROOT = Path(__file__).resolve().parents[3]


class HandoffGateTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        state = self.tmp / "state"
        for shelf in ("eindri-reports", "eindri-questions", "eindri-delivered"):
            (state / shelf).mkdir(parents=True)
        self.env = {"HOME": str(self.tmp), "YMIR_HOME": str(self.tmp / "home"), "BROKK_STATE_OVERRIDE": str(state),
                    "BROKK_ROOT_OVERRIDE": str(CODE_ROOT)}
        self.paths = watch.arm_paths(self.env)
        self.sweeps = 0
        self.code = 0

    def runner(self, argv, **kwargs):
        self.sweeps += argv[-1] == "sweep"
        return proc.Completed(argv, self.code, "", "")

    def cycle(self, now: float, **env: str) -> int:
        watch.sweep_handoff_when_due(self.paths, env={**self.env, **env}, runner=self.runner, now=now)
        return self.sweeps

    def test_two_cycles_with_no_shelf_change_sweep_once(self) -> None:
        self.cycle(1000)
        self.assertEqual(self.cycle(1005), 1)

    def test_a_new_report_or_question_sweeps_on_the_next_cycle(self) -> None:
        self.cycle(1000)
        (self.paths.reports / "a.md").write_text("done\n")
        self.assertEqual(self.cycle(1005), 2)
        (self.paths.questions / "a.md").write_text("which?\n")
        self.assertEqual(self.cycle(1010), 3)
        self.assertEqual(self.cycle(1015), 3)

    def test_a_quiet_house_is_swept_once_a_minute_and_early_sweeps_do_not_move_the_minute(self) -> None:
        self.cycle(1000)
        (self.paths.reports / "a.md").write_text("done\n")
        self.cycle(1030)
        self.assertEqual(self.cycle(1059), 2)
        self.assertEqual(self.cycle(1060), 3)

    def test_a_failed_sweep_is_asked_again(self) -> None:
        self.code = 1
        self.cycle(1000)
        self.assertEqual(self.cycle(1005), 2)

    def test_a_floor_of_zero_sweeps_every_cycle(self) -> None:
        self.cycle(1000, EINDRI_SLOW_SWEEP_SECONDS="0")
        self.assertEqual(self.cycle(1005, EINDRI_SLOW_SWEEP_SECONDS="0"), 2)


if __name__ == "__main__":
    unittest.main()
