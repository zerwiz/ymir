#!/usr/bin/env python3
"""The candidate's table (RULES/59): proven only when every expected machine answered at this head and every cell passes."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

DOOR = Path(__file__).resolve().parent.parent / "candidate-table.py"
HEAD = "c888ad2b11fd0000"


def row(machine, **kw):
    base = {"machine": machine, "head": HEAD, "release": "c888ad2b11fd", "units": "0 failed", "eir": "pass",
            "contracts": "0 red", "tests": "pass", "apps_check": "pass",
            "apps": {"smidja": "pass", "rodd": "n/a"}}
    base.update(kw)
    return base


class Table(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.tmp.cleanup()

    def run_door(self, rows, expect="a,b", head=HEAD, extra=()):
        paths = []
        for i, r in enumerate(rows):
            p = Path(self.tmp.name) / f"{i}.json"
            p.write_text(json.dumps(r))
            paths.append(str(p))
        return subprocess.run([sys.executable, str(DOOR), "--head", head, "--expect", expect, *extra, *paths],
                              capture_output=True, text=True)

    def test_every_machine_green_is_proven_and_one_column_per_app(self):
        r = self.run_door([row("a"), row("b")])
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertIn("| machine | head | release | units | eir | contracts | tests | apps_check | smidja | rodd |", r.stdout)
        self.assertIn("Proven on every machine", r.stdout)

    def test_a_machine_with_no_row_blocks_and_is_named(self):
        r = self.run_door([row("a")])
        self.assertEqual(r.returncode, 1)
        self.assertIn("b: no row", r.stdout)

    def test_an_unreachable_machine_is_a_named_row_and_still_blocks(self):
        r = self.run_door([row("a"), {"machine": "b", "state": "unreachable", "why": "ssh timed out"}])
        self.assertEqual(r.returncode, 1)
        self.assertIn("b: unreachable — ssh timed out", r.stdout)

    def test_a_failed_state_blocks_even_when_every_cell_is_green_or_n_a(self):
        # the cand-follow row a judge reproduced: state FAIL, every cell pass or n/a (tests n/a, apps n/a)
        r = self.run_door([row("a"), row("b", state="FAIL", why="flipped, but the checks are red (rc 1)",
                                      tests="n/a", apps={"smidja": "n/a", "rodd": "n/a"})])
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("b: state is `FAIL` — flipped, but the checks are red (rc 1)", r.stdout)
        self.assertNotIn("Proven on every machine", r.stdout)

    def test_a_red_app_or_contract_blocks(self):
        r = self.run_door([row("a"), row("b", apps={"smidja": "FAIL: preflight", "rodd": "n/a"}, contracts="2 red")])
        self.assertEqual(r.returncode, 1)
        self.assertIn("app smidja is `FAIL: preflight`", r.stdout)
        self.assertIn("contracts is `2 red`", r.stdout)

    def test_a_row_for_another_head_is_stale(self):
        r = self.run_door([row("a"), row("b", head="3c4f2af920aa")])
        self.assertEqual(r.returncode, 1)
        self.assertIn("stale", r.stdout)

    def test_a_blank_cell_is_not_a_pass_and_an_app_a_machine_lacks_says_n_a(self):
        r = self.run_door([row("a"), row("b", apps={"smidja": "pass"})])
        self.assertEqual(r.returncode, 1)
        self.assertIn("app `rodd` has no answer", r.stdout)
        r = self.run_door([row("a"), row("b", tests="")])
        self.assertIn("`tests` is blank", r.stdout)

    def test_an_expected_app_no_machine_reported_is_still_a_column(self):
        r = self.run_door([row("a"), row("b")], extra=("--apps", "hlidskjalf"))
        self.assertEqual(r.returncode, 1)
        self.assertIn("app `hlidskjalf` has no answer", r.stdout)

    def test_usage(self):
        self.assertEqual(subprocess.run([sys.executable, str(DOOR)], capture_output=True).returncode, 2)


if __name__ == "__main__":
    unittest.main()
