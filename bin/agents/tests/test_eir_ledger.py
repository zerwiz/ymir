#!/usr/bin/env python3
"""Eir remembers what breaks, and names what breaks twice (plan 356, Part 3). Invented surfaces, a temp home."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

DOOR = Path(__file__).resolve().parents[1] / "eir_ledger.py"
EIR = DOOR.with_name("eir-doctor.sh")


class Ledger(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.book = self.home / "state" / "eir" / "ledger.jsonl"

    def tearDown(self):
        self.tmp.cleanup()

    def record(self, rows: str, *args: str, at: str = "") -> str:
        env = {**os.environ, "YMIR_HOME": str(self.home), "YMIR_SEAT": "seat-a", "EIR_NOW": at}
        r = subprocess.run([sys.executable, str(DOOR), "record", *args], input=rows, env=env,
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout

    def lines(self) -> list:
        return [json.loads(l) for l in self.book.read_text().splitlines()]

    def day(self, back: int) -> str:
        return (datetime.now(timezone.utc) - timedelta(days=back)).isoformat()

    def test_every_surface_gets_a_line_with_its_verdict(self):
        self.record("  \"a\",\"ok\",\"fine\"\n  \"b\",\"broken\",\"unit failed, exit 1\"\n  \"c\",\"skip\",\"not this role\"\n"
                    "  \"d\",\"ok\",\"fine\"\n  \"e\",\"broken\",\"still down\"\n",
                    "--mended", "d", "--failed", "e")
        got = {r["surface"]: r["verdict"] for r in self.lines()}
        self.assertEqual(got, {"a": "green", "b": "red", "c": "skipped", "d": "mended", "e": "mend-failed"})
        b = next(r for r in self.lines() if r["surface"] == "b")
        self.assertEqual((b["machine"], b["cause"]), ("seat-a", "unit failed, exit 1"))

    def test_a_second_day_red_is_named_once(self):
        row = "  \"b\",\"broken\",\"down\"\n"
        self.assertNotIn("repeat", self.record(row, at=self.day(2)))
        self.assertNotIn("repeat", self.record(row, at=self.day(2)))      # the same day is one break
        out = self.record(row)
        self.assertIn("repeat: b", out)
        self.assertNotIn("repeat", self.record(row))                      # asked once a week

    def test_an_old_break_is_not_a_repeat(self):
        row = "  \"b\",\"broken\",\"down\"\n"
        self.record(row, at=self.day(20))
        self.assertNotIn("repeat", self.record(row))

    def test_the_ledger_only_appends(self):
        self.record("  \"a\",\"ok\",\"fine\"\n")
        first = self.book.read_text()
        self.record("  \"a\",\"ok\",\"fine\"\n")
        self.assertTrue(self.book.read_text().startswith(first))

    def test_eir_writes_it(self):
        reg = self.home / "surfaces.yaml"
        reg.write_text('version: 1\nsurfaces:\n  - { name: tsafe, risk: safe, roles: all, why: "test" }\n')
        fake = self.home / "fake.sh"
        fake.write_text("s_tsafe() { return 0; }\n")
        env = {**os.environ, "YMIR_HOME": str(self.home), "YMIR_SEAT": "seat-a", "YMIR_EIR_TEST": "1",
               "YMIR_EIR_LEDGER": "1", "YMIR_EIR_REGISTER": str(reg), "YMIR_EIR_TEST_SURFACES": str(fake),
               "YMIR_EIR_ROLES": ""}
        subprocess.run(["bash", str(EIR), "check"], env=env, capture_output=True, text=True, timeout=300)
        self.assertEqual([r["surface"] for r in self.lines()], ["tsafe"])


if __name__ == "__main__":
    unittest.main()
