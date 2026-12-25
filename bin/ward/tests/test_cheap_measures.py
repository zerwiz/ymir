#!/usr/bin/env python3
"""The measures of plan 429 are read from the state's own ledgers — counted, never guessed."""
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import datetime
from pathlib import Path

DOOR = Path(__file__).resolve().parent.parent / "cheap-measures.py"


class Measures(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.st = Path(self.tmp.name)
        (self.st / ".reviewed").mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def read(self, *a):
        r = subprocess.run([sys.executable, str(DOOR), *a, "--json"], capture_output=True, text=True,
                           env={**os.environ, "YMIR_STATE_DIR": str(self.st)})
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_wakes_are_counted_per_hour_and_class(self):
        today = datetime.now().strftime("%Y-%m-%d")
        lines = [f"{today} 10:0{i} EET — eindri x{i} reported\tclass=report" for i in range(5)]
        lines += [f"{today} 11:00 EET — Allfather said it\tclass=voice", f"{today} 11:05 EET — no class here"]
        lines += ["2001-01-01 01:00 EET — ancient\tclass=report"]
        (self.st / ".wake-queue").write_text("\n".join(lines) + "\n")
        w = self.read()["wakes"]
        self.assertEqual((w["lines"], w["peak_per_hour"], w["hours_seen"]), (7, 5, 2))
        self.assertEqual(w["by_class"], {"report": 5, "voice": 1, "unclassed": 1})

    def test_judge_runs_are_counted_per_day(self):
        for n in "abc":
            (self.st / ".reviewed" / f"{n}.judged").write_text("x")
        old = self.st / ".reviewed" / "old.judged"
        old.write_text("x")
        t = time.time() - 9 * 86400
        os.utime(old, (t, t))
        j = self.read()["judges"]
        self.assertEqual((j["judge_runs"], j["peak_per_day"]), (3, 3))
        self.assertEqual(self.read("--days", "30")["judges"]["judge_runs"], 4)

    def test_local_steps_and_their_share(self):
        now = int(time.time())
        rows = [{"ts": now, "task": "summarise", "ok": True, "prompt_tokens": 10, "completion_tokens": 5},
                {"ts": now, "task": "triage", "ok": True, "prompt_tokens": 4, "completion_tokens": 1},
                {"ts": now, "task": "triage", "ok": False}]
        (self.st / "cheap-steps.jsonl").write_text("\n".join(json.dumps(r) for r in rows) + "\n")
        l = self.read()["local"]
        self.assertEqual((l["steps"], l["answered_locally"], l["fell_back_to_cloud"], l["local_tokens"]), (3, 2, 1, 20))
        self.assertEqual(l["local_share"], 0.667)

    def test_an_empty_state_reads_zero_and_cloud_spend_is_never_invented(self):
        d = self.read()
        self.assertEqual((d["wakes"]["lines"], d["judges"]["judge_runs"], d["local"]["steps"]), (0, 0, 0))
        self.assertIsNone(d["local"]["local_share"])
        self.assertIn("not read here", d["cloud_spend_by_model"])


if __name__ == "__main__":
    unittest.main()
