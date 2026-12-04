#!/usr/bin/env python3
"""Garmr's hound stays cheap per exec (2026-12-03).

`_close` re-read the whole exec_seen.txt for EVERY exec (5,207 lines, 544 KB on a dev box), and every cargo
build grew it, so a fork storm made the hound burn half a core. Here, against a fenced state dir:

  · 10,000 exec groups cost ONE read of the seen file
  · 10,000 exec groups fit a CPU budget (2.0 s here; the old code took about 40x that against the same file)
  · cargo target and rustdoctest binaries are counted, never stored, never reported
  · a new real binary is still reported once, then remembered in memory and on disk
  · the patterns come from the config (`hound.exec.throwaway`), an empty list turns the skip off

    python3 tests/test_garmr_hound_exec_cost.py
"""

from __future__ import annotations

import os
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin" / "ward" / "garmr"))

import hound  # noqa: E402

BUDGET_SECONDS = 2.0


def group(exe: str) -> dict:
    return {"_key": "ymir-exec", "pid": "1", "uid": "1000", "comm": "x", "exe": exe,
            "_argv": [exe], "_epoch": 1763650000.0}


class ExecCost(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self._env = os.environ.get("GARMR_STATE_DIR")
        os.environ["GARMR_STATE_DIR"] = self.tmp.name
        # a seen file the size of the measured one: 5,000 lines, most of them build artefacts
        lines = [f"/usr/bin/tool{i}" for i in range(1200)]
        lines += [f"/home/u/proj/target/debug/build/crate{i}/out/it-{i}" for i in range(3800)]
        Path(self.tmp.name, "exec_seen.txt").write_text("\n".join(lines) + "\n")
        hound._SEEN, hound._SEEN_READS, hound.THROWAWAY_COUNT = None, 0, 0
        self._cfg = hound._EXEC_CFG
        hound._EXEC_CFG = {"mode": "first_seen"}

    def tearDown(self):
        hound._EXEC_CFG = self._cfg
        hound._SEEN = None
        if self._env is None:
            os.environ.pop("GARMR_STATE_DIR", None)
        else:
            os.environ["GARMR_STATE_DIR"] = self._env
        self.tmp.cleanup()

    def test_ten_thousand_execs_one_read_and_in_budget(self):
        start = time.process_time()
        for i in range(10_000):
            hound._close(group(f"/usr/bin/tool{i % 1200}"))
        spent = time.process_time() - start
        self.assertEqual(hound._SEEN_READS, 1, "the seen file must be read once per process")
        self.assertLess(spent, BUDGET_SECONDS, f"10,000 execs cost {spent:.2f} CPU-s (budget {BUDGET_SECONDS})")

    def test_build_artefacts_are_counted_not_stored(self):
        before = Path(self.tmp.name, "exec_seen.txt").read_text()
        rows = hound._close(group("/home/u/proj/target/debug/deps/mycrate-abc123"))
        rows += hound._close(group("/tmp/rustdoctestXYZ/rust_out"))
        self.assertEqual(rows, [])
        self.assertEqual(hound.THROWAWAY_COUNT, 2)
        self.assertEqual(Path(self.tmp.name, "exec_seen.txt").read_text(), before)
        self.assertNotIn("/home/u/proj/target/debug/build/crate1/out/it-1", hound._seen_binaries())

    def test_a_new_binary_is_reported_once(self):
        first = hound._close(group("/opt/new/thing"))
        again = hound._close(group("/opt/new/thing"))
        self.assertEqual(len(first), 1)
        self.assertTrue(first[0]["first_seen"])
        self.assertEqual(again, [])
        self.assertIn("/opt/new/thing", Path(self.tmp.name, "exec_seen.txt").read_text())

    def test_config_decides_the_patterns(self):
        hound._EXEC_CFG = {"mode": "first_seen", "throwaway": []}
        rows = hound._close(group("/home/u/proj/target/debug/deps/mycrate-abc123"))
        self.assertEqual(len(rows), 1, "an empty throwaway list turns the skip off")


if __name__ == "__main__":
    unittest.main(verbosity=2)
