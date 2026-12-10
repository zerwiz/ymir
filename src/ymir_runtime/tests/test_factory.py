"""The factory road: which road a brief takes, and who says 'done'."""

from __future__ import annotations

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import factory, proc

BRIEF = """## Bearings
Every change leaves by pull request. Open a PR when done.

<!-- eindri-sender:v1 -->
## Your sender
Done when: you have told them.

---

# Task

Add a greeting.
Test command: `python3 -m unittest greet`

# Delivery contract

- Mode: local-only.
- Done when: `greet()` returns hello and its test passes.

---

<!-- well-recall:v1 -->
## What the well remembers
open a PR
"""

GREEN = [("plan", "success"), ("commit_plan", "success"), ("build", "success"), ("test_1", "success"),
         ("review_1", "success"), ("commit_build", "success"), ("document", "success")]


def trace(path: Path, phases=GREEN, session="success", gates=(), smidja_id="aaaa1111") -> Path:
    db = sqlite3.connect(path)
    db.executescript(
        "CREATE TABLE sessions (smidja_id TEXT, status TEXT);"
        "CREATE TABLE phases (phase_id TEXT, smidja_id TEXT, seq INTEGER, name TEXT, owner TEXT, status TEXT);"
        "CREATE TABLE gate_results (id INTEGER PRIMARY KEY, smidja_id TEXT, phase_id TEXT, gate TEXT, passed INTEGER);"
    )
    db.execute("INSERT INTO sessions VALUES (?,?)", (smidja_id, session))
    for seq, (name, status) in enumerate(phases, 1):
        db.execute("INSERT INTO phases VALUES (?,?,?,?,?,?)", (name, smidja_id, seq, name, "x", status))
    for phase, gate, passed in gates:
        db.execute("INSERT INTO gate_results (smidja_id, phase_id, gate, passed) VALUES (?,?,?,?)",
                   (smidja_id, phase, gate, passed))
    db.commit()
    db.close()
    return path


class Brief(unittest.TestCase):
    def test_only_the_errand_is_read(self):
        self.assertIn("greet()", factory.done_when(BRIEF))
        self.assertFalse(factory.wants_pr(BRIEF), "the house core and the recall are not the errand")
        self.assertEqual(factory.test_command(BRIEF), "python3 -m unittest greet")
        request = factory.request_for(BRIEF)
        self.assertIn("Add a greeting.", request)
        self.assertIn("Done means: `greet()`", request)
        self.assertNotIn("Bearings", request)
        self.assertNotIn("well remembers", request)

    def test_a_pr_is_wanted_when_the_errand_says_so(self):
        self.assertTrue(factory.wants_pr("# Task\nx\n\n# Delivery contract\n- Mode: push-and-PR.\n"))


class Choice(unittest.TestCase):
    def choose(self, brief=BRIEF, stamped=True, **kwargs):
        def runner(argv, **_):
            code = 1 if "cat-file" in argv and not stamped else 0
            return proc.Completed(argv, code, "", "")

        with tempfile.TemporaryDirectory() as tmp:
            return factory.choose(brief, project=Path(tmp), seat_id="t", env={}, runner=runner,
                                  probe=lambda name: f"/bin/{name}", **kwargs)

    def test_a_task_with_a_testable_done_goes_to_the_smithy(self):
        self.assertEqual(self.choose()[0], "factory")

    def test_everything_else_goes_to_a_pane_and_says_why(self):
        cases = {
            "# Task": self.choose("look around the logs"),
            "done when": self.choose("# Task\nexplore the fleet\n"),
            "pi only": self.choose(harness="claude"),
            "not a build": self.choose(work="research"),
            "pull request": self.choose(pr="o/r#1"),
            "no stamped smithy": self.choose(stamped=False),
        }
        for words, (road, why) in cases.items():
            self.assertEqual(road, "pane", words)
            self.assertIn(words, why)


class Model(unittest.TestCase):
    def runner(self, served, default):
        def run(argv, **_):
            if argv[-1] == "default":
                return proc.Completed(argv, 0, default + "\n", "")
            return proc.Completed(argv, 0 if argv[-1] in served else 1, "", "")
        return run

    def test_online_first_then_home_then_local(self):
        pick = lambda env, served: factory.pick_model(
            "", root=Path("/r"), env=env, runner=self.runner(served, "home/m"))[0]
        env = {"SMIDJA_ONLINE_MODEL": "on/m", "SMIDJA_LOCAL_MODEL": "local/m"}
        self.assertEqual(pick(env, {"on/m", "home/m", "local/m"}), "on/m")
        self.assertEqual(pick(env, {"home/m", "local/m"}), "home/m")
        self.assertEqual(pick(env, {"local/m"}), "local/m")
        with self.assertRaises(ValueError):
            pick(env, set())

    def test_a_named_model_is_never_swapped(self):
        with self.assertRaises(ValueError):
            factory.pick_model("no/such", root=Path("/r"), env={}, runner=self.runner({"home/m"}, "home/m"))


class Judgement(unittest.TestCase):
    def judge(self, **kwargs):
        with tempfile.TemporaryDirectory() as tmp:
            return factory.verdict(trace(Path(tmp) / "s.db", **kwargs), "aaaa1111")

    def test_every_phase_green_is_success(self):
        self.assertTrue(self.judge().passed)

    def test_a_failing_gate_is_never_success(self):
        result = self.judge(gates=[("build", "diff_matches_claims", 0)])
        self.assertFalse(result.passed)
        self.assertIn("gate diff_matches_claims failed in phase build", result.why)

    def test_a_gate_that_passed_on_retry_counts_its_last_answer(self):
        self.assertTrue(self.judge(gates=[("build", "g", 0), ("build", "g", 1)]).passed)

    def test_a_failed_phase_a_missing_phase_and_a_rejected_run_all_fail(self):
        self.assertFalse(self.judge(phases=GREEN[:-1] + [("document", "fail")]).passed)
        self.assertIn("phase document never ran", self.judge(phases=GREEN[:-1]).why)
        # green phases, red suite: the chain's own acceptance settles the session
        self.assertFalse(self.judge(session="fail").passed)

    def test_no_trace_is_not_success(self):
        self.assertFalse(factory.verdict("/nonexistent/s.db", "aaaa1111").passed)


class Run(unittest.TestCase):
    """The pane's process exits 0 in both cases. Only the trace differs."""

    def go(self, **trace_kwargs):
        calls = []
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            db = trace(state / "s.db", **trace_kwargs)
            spec = {"seat_id": "t", "smidja_id": "aaaa1111", "chain": "sdlc", "model": "p/m",
                    "worktree": tmp, "request": "r", "db": str(db), "pr": False, "test_command": ""}
            factory.spec_path(state, "t").write_text(json.dumps(spec))

            def runner(argv, **_):
                calls.append(argv)
                return proc.Completed(argv, 0, "eindri/t\n" if "--show-current" in argv else "", "")

            class Exited:
                def __init__(self, *_, **__):
                    pass

                def poll(self):
                    return 0

            code = factory.run("t", state, env={}, runner=runner, launch=Exited, poll=0)
            started = factory.started_path(state, "t").is_file()
        acclaim = next(a for a in calls if any("eindri-acclaim.sh" in part for part in a))
        return code, acclaim, started

    def test_a_clean_exit_over_a_failed_gate_is_reported_failed(self):
        code, acclaim, started = self.go(gates=[("review_1", "verdict_consistent", 0)])
        self.assertEqual(code, 1)
        self.assertEqual(acclaim[acclaim.index("--terminal") + 1], "failed")
        self.assertTrue(started)

    def test_an_earned_run_is_reported_done_with_the_verdict_as_evidence(self):
        code, acclaim, _ = self.go()
        self.assertEqual(code, 0)
        self.assertEqual(acclaim[acclaim.index("--terminal") + 1], "done")
        self.assertIn("factory verdict aaaa1111", acclaim[acclaim.index("--evidence") + 1])


if __name__ == "__main__":
    unittest.main()
