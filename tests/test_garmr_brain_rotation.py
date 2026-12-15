#!/usr/bin/env python3
"""The proof that the judge follows the findings file across a rotation (plan 98, 2026-12-14).

The brain kept a bare byte offset into findings.jsonl. When the hound rotated the file at
`max_bytes` (common.rotate moves it aside and a new one begins), the offset pointed past the end
of the new, smaller file: the brain read nothing, saved the same offset, and never judged again.
Here a HIGH finding written after a rotation must reach the judge, and the tail the old file
gained just before it moved must not be lost either.

    python3 tests/test_garmr_brain_rotation.py
"""

from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin" / "ward" / "garmr"))

import brain  # noqa: E402
import common  # noqa: E402


def row(n: int, kind: str = "exec") -> dict:
    return {"ts": f"2026-12-14T10:00:{n:02d}+0000", "sense": "audit", "kind": kind,
            "comm": f"proc{n}", "pid": 1000 + n, "uid": 1000, "target": f"/usr/bin/p{n}"}


class JudgeFollowsRotation(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.findings = base / "log" / "findings.jsonl"
        self.findings.parent.mkdir()
        self.state = base / "state"
        cfg = base / "guardian.yaml"
        cfg.write_text(json.dumps({"hound": {"findings": str(self.findings), "max_bytes": 1}}))
        self.env = mock.patch.dict(os.environ, {"GARMR_STATE_DIR": str(self.state),
                                                "GARMR_CONFIG": str(cfg),
                                                "YMIR_HOME": str(base / "home")})
        self.env.start()
        self.seen: list[dict] = []

        def fake_judge(rows, cfg, dry_run=False, max_escalations=1, escalate_ok=True, live=False):
            # The door, the speaker and the ladder stay shut in a test: record what was judged.
            self.seen.extend(rows)
            return [{**r, "severity": "INFO", "line": ""} for r in rows]

        self.patches = [mock.patch.object(brain, "judge", fake_judge),
                        mock.patch.object(brain, "paused", lambda: False),
                        mock.patch.object(sys, "argv", ["brain.py", "--once", "--no-escalate"])]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()
        self.env.stop()
        self.tmp.cleanup()

    def write(self, rows: list[dict]) -> None:
        common.append_findings(str(self.findings), rows)

    def run_pass(self) -> list[str]:
        before = len(self.seen)
        with open(os.devnull, "w") as quiet, mock.patch("sys.stdout", new=quiet):
            brain.main()
        return [r["comm"] for r in self.seen[before:]]

    def test_a_finding_after_rotation_reaches_the_judge(self):
        self.write([row(i) for i in range(20)])
        self.assertEqual(len(self.run_pass()), 20)
        # The hound appends a last row to the old file, then rotates it (max_bytes=1) and
        # starts a new, smaller file holding the finding that must be spoken.
        self.write([row(20)])
        common.rotate(str(self.findings), 1)
        self.assertFalse(self.findings.exists(), "the rotation must move the file aside")
        self.write([row(21, kind="sensitive_open")])
        judged = self.run_pass()
        self.assertIn("proc21", judged, "a finding written after the rotation never reached the judge")
        self.assertIn("proc20", judged, "the old file's last tail was lost at the rotation")
        # And the next pass carries on in the new file, judging nothing twice.
        self.write([row(22)])
        self.assertEqual(self.run_pass(), ["proc22"])

    def test_an_old_bare_offset_past_the_end_starts_again(self):
        # The state every seat carries today: a bare integer far past the new file's end.
        self.state.mkdir(parents=True, exist_ok=True)
        (self.state / "offset").write_text("5242880")
        self.write([row(1, kind="sensitive_open")])
        self.assertEqual(self.run_pass(), ["proc1"])

    def test_a_half_written_line_waits_for_the_next_pass(self):
        self.write([row(1)])
        with open(self.findings, "a") as handle:
            handle.write('{"kind": "exec", "comm": "pro')
        self.assertEqual(self.run_pass(), ["proc1"])
        with open(self.findings, "a") as handle:
            handle.write('c2", "pid": 2}\n')
        self.assertEqual(self.run_pass(), ["proc2"])

    def test_a_bounded_pass_leaves_the_rest_for_the_next(self):
        self.write([row(i) for i in range(5)])
        with mock.patch.object(sys, "argv", ["brain.py", "--once", "--no-escalate", "--max-lines", "3"]):
            self.assertEqual(len(self.run_pass()), 3)
            self.assertEqual(len(self.run_pass()), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
