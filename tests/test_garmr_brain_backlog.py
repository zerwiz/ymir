#!/usr/bin/env python3
"""A backlog is judged into the record without speaking; only a new finding alerts (2026-12-15).

After a pin flip the judge read its whole backlog and sent every old finding through the notify door.

    python3 tests/test_garmr_brain_backlog.py
"""

from __future__ import annotations

import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin" / "ward" / "garmr"))

import brain  # noqa: E402
import common  # noqa: E402


def row(n: int, age: float) -> dict:
    ts = time.strftime("%Y-%m-%dT%H:%M:%S%z", time.localtime(time.time() - age))
    return {"ts": ts, "sense": "audit", "kind": "exec", "comm": f"proc{n}", "pid": str(1000 + n),
            "uid": "1000", "exe": f"/tmp/p{n}", "target": f"/tmp/p{n}"}


class BacklogIsQuiet(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.findings = base / "findings.jsonl"
        self.state = base / "state"
        cfg = base / "guardian.yaml"
        cfg.write_text(json.dumps({"hound": {"findings": str(self.findings)}}))
        self.patches = [
            mock.patch.dict(os.environ, {"GARMR_STATE_DIR": str(self.state), "GARMR_CONFIG": str(cfg),
                                         "YMIR_HOME": str(base / "home")}),
            mock.patch.object(brain, "paused", lambda: False),
            mock.patch.object(sys, "argv", ["brain.py", "--once"]),
        ]
        for p in self.patches:
            p.start()
        # every road that leaves the judge is held here
        self.mocks = {}
        for name, value in (("_door", {"door": "ok"}), ("_event", None), ("_speak", None),
                            ("_rune", None), ("_escalate", None)):
            p = mock.patch.object(brain, name, return_value=value)
            self.mocks[name] = p.start()
            self.patches.append(p)

    def tearDown(self):
        for p in reversed(self.patches):
            p.stop()
        self.tmp.cleanup()

    def run_pass(self) -> None:
        with open(os.devnull, "w") as quiet, mock.patch("sys.stdout", new=quiet):
            brain.main()

    def record(self) -> list[dict]:
        return [json.loads(line) for line in (self.state / "judged.jsonl").read_text().splitlines()]

    def spoken(self) -> int:
        return sum(self.mocks[n].call_count for n in ("_door", "_speak", "_rune", "_escalate"))

    def test_a_backlog_speaks_nothing_and_a_new_finding_speaks_once(self):
        common.append_findings(str(self.findings), [row(i, age=3600 + i) for i in range(1000)])
        self.run_pass()
        self.assertEqual(self.spoken(), 0)
        self.assertEqual(len(self.record()), 1000)
        self.assertTrue(all(r["quiet"] == "backlog" and r["severity"] == "HIGH" for r in self.record()))
        common.append_findings(str(self.findings), [row(2000, age=5)])
        self.run_pass()
        self.assertEqual(self.mocks["_door"].call_count, 1)
        self.assertNotIn("quiet", self.record()[-1])

    def test_a_time_that_cannot_be_read_still_speaks(self):
        common.append_findings(str(self.findings), [{**row(1, age=0), "ts": "?"}])
        self.run_pass()
        self.assertEqual(self.mocks["_door"].call_count, 1)


class DoorAnswers(unittest.TestCase):
    def test_a_held_back_line_is_not_an_absent_door(self):
        for decision in ("send", "duplicate", "silenced", "collapsed"):
            done = mock.Mock(stdout=f'notify[1]{{decision}}:\n  "{decision}","garmr"\n')
            with mock.patch.object(brain.subprocess, "run", return_value=done):
                self.assertIsNotNone(brain._door("line", "HIGH"), decision)


if __name__ == "__main__":
    unittest.main(verbosity=2)
