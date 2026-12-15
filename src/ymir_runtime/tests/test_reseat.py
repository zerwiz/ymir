"""A vanished seat is noticed on one poll and re-seated once; the helm is told."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import heartbeat, reseat

from .support import Recorder, completed


class ReseatTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.state = Path(tmp.name)
        self.worktree = self.state / "wt"
        self.worktree.mkdir()
        (self.state / "launch.sh").write_text("exec true\n")
        (self.state / "prompt.md").write_text("# Task\n")
        self.started: list[str] = []

    def errand(self, status: str = "working: launched", **meta: str) -> dict[str, str]:
        record = {"engine": "ymir_runtime/phase1", "backend": "herdr", "window": "wX:p1",
                  "worktree": str(self.worktree), "launch": str(self.state / "launch.sh"),
                  "prompt": str(self.state / "prompt.md"), **meta}
        heartbeat.write_meta(self.state, "probe", record)
        heartbeat.append(self.state, "probe", status)
        return record

    def herdr(self, agents: list[dict] | None) -> Recorder:
        if agents is None:
            return Recorder(responses={"herdr agent list": completed(1, "", "no server")})
        return Recorder(responses={"herdr agent list": completed(0, json.dumps({"result": {"agents": agents}}))})

    def sweep(self, agents: list[dict] | None) -> list[str]:
        return reseat.sweep(self.state, env={"HDR": "herdr"}, runner=self.herdr(agents),
                            start=lambda _state, seat_id, _env: self.started.append(seat_id))

    def test_a_vanished_seat_is_started_again_on_the_first_look(self) -> None:
        self.errand()
        self.assertEqual(self.sweep([]), ["probe"])

    def test_a_standing_agent_is_left_alone_in_its_pane_or_its_worktree(self) -> None:
        self.errand()
        self.assertEqual(self.sweep([{"pane_id": "wX:p1"}]), [])
        self.assertEqual(self.sweep([{"pane_id": "wZ:p9", "foreground_cwd": str(self.worktree)}]), [])

    def test_a_silent_backend_judges_nobody(self) -> None:
        self.errand()
        self.assertEqual(self.sweep(None), [])

    def test_only_once(self) -> None:
        self.errand()
        self.assertTrue(reseat.claim(self.state, "probe", "first"))
        self.assertFalse(reseat.claim(self.state, "probe", "second"))
        self.assertEqual(self.sweep([]), [])

    def test_a_second_caller_is_told_a_reseat_is_under_way(self) -> None:
        # the liveness sweep runs in the same arm cycle; a refusal here made it wake the helm too
        self.errand()
        reseat.claim(self.state, "probe", "the arm started it")
        seated, detail = reseat.reseat("probe", env={"BROKK_STATE_OVERRIDE": str(self.state)}, runner=self.herdr([]))
        self.assertEqual((seated, detail), (True, "a re-seat is under way"))

    def test_an_errand_that_ended_reported_or_was_closed_stays_down(self) -> None:
        for status in ("done: shipped", "failed: gave up", "needs-decision: which?", "paused: waiting"):
            with self.subTest(status):
                self.errand(status)
                self.assertEqual(self.sweep([]), [])
        self.errand()
        (self.state / "probe.seat-closed").write_text("closed\n")
        self.assertEqual(self.sweep([]), [])
        (self.state / "probe.seat-closed").unlink()
        (self.state / "eindri-reports").mkdir()
        (self.state / "eindri-reports" / "probe.md").write_text("done\n")
        self.assertEqual(self.sweep([]), [])

    def test_a_seat_another_engine_made_is_not_touched(self) -> None:
        self.errand(engine="")
        self.assertEqual(self.sweep([]), [])

    def test_a_closed_lifecycle_record_is_terminal(self) -> None:
        self.errand()
        (self.state / "errands").mkdir()
        (self.state / "errands" / "probe.life").write_text(
            "2026-12-15T00:00:00Z\tclosed\tstopped (pane and worktree processes)\n", encoding="utf-8")
        self.assertEqual(self.sweep([]), [])

    def test_a_done_seat_is_not_a_vanish(self) -> None:
        self.errand(seat_state="done")
        self.assertEqual(self.sweep([]), [])

    def test_a_pane_closed_by_hand_is_not_reseated(self) -> None:
        self.errand()
        rec = Recorder(responses={
            "herdr agent list": completed(0, json.dumps({"result": {"agents": []}})),
            "herdr pane list": completed(0, json.dumps({"result": {"panes": []}})),
        })
        started: list[str] = []
        self.assertEqual(reseat.sweep(self.state, env={"HDR": "herdr"}, runner=rec,
                                      start=lambda _state, seat_id, _env: started.append(seat_id)), [])
        self.assertFalse(started)
        self.assertTrue(any("eindri-control.sh" in " ".join(call) and "closed-by-hand" in call
                            for call in rec.calls), rec.calls)

    def test_a_pane_still_standing_without_its_agent_is_reseated(self) -> None:
        self.errand()
        rec = Recorder(responses={
            "herdr agent list": completed(0, json.dumps({"result": {"agents": []}})),
            "herdr pane list": completed(0, json.dumps({"result": {"panes": [{"pane_id": "wX:p1"}]}})),
        })
        started: list[str] = []
        self.assertEqual(reseat.sweep(self.state, env={"HDR": "herdr"}, runner=rec,
                                      start=lambda _state, seat_id, _env: started.append(seat_id)), ["probe"])


if __name__ == "__main__":
    unittest.main()
