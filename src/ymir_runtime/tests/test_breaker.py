"""The breaker (plan 304 phase 4): run cap, idempotency key, no progress, daily cost cap, terminal reasons."""

from __future__ import annotations

import json
import shutil
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import breaker

NODE = shutil.which("node")


class BreakerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="breaker-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.env = {"PATH": "/usr/bin:/bin", "HOME": str(self.tmp / "user"),
                    "YMIR_HOME": str(self.tmp / "home"), "YMIR_STATE_DIR": str(self.tmp / "state"),
                    "PI_CODING_AGENT_DIR": str(self.tmp / "pi")}
        self.brk = breaker.Breaker(self.env)

    def queue(self) -> list[str]:
        path = self.tmp / "state" / ".wake-queue"
        return path.read_text().splitlines() if path.exists() else []

    def events(self) -> list[dict]:
        return [json.loads(l) for l in (self.tmp / "state/breaker/events.jsonl").read_text().splitlines()]

    def test_a_done_key_is_a_no_op_that_says_so(self) -> None:
        self.assertEqual(self.brk.claim("merge:o/r#1")[0], breaker.OK)
        self.assertEqual(self.brk.claim("merge:o/r#1")[0], breaker.BUSY)
        self.brk.done("merge:o/r#1")
        code, said = self.brk.claim("merge:o/r#1")
        self.assertEqual(code, breaker.ALREADY)
        self.assertIn("no-op", said)
        self.brk.release("merge:o/r#1")
        self.assertEqual(self.brk.claim("merge:o/r#1")[0], breaker.ALREADY, "a done key is never released")

    def test_a_failed_or_abandoned_claim_can_be_taken_again(self) -> None:
        self.brk.claim("k")
        self.brk.release("k")
        self.assertEqual(self.brk.claim("k")[0], breaker.OK)
        later = breaker.Breaker(self.env, now=self.brk.now() + breaker.CLAIM_TTL + 1)
        self.assertEqual(later.claim("k")[0], breaker.OK, "a run that died does not hold the key for ever")

    def test_the_fourth_attempt_escalates_with_one_wake(self) -> None:
        codes = [self.brk.attempt("judge", "o/r#2@abc")[0] for _ in range(5)]
        self.assertEqual(codes, [0, 0, 0, breaker.ESCALATED, breaker.ESCALATED])
        self.assertEqual(len(self.queue()), 1)
        self.assertEqual([e["reason"] for e in self.events() if e["kind"] == "end"], ["escalated"])
        self.assertEqual(self.brk.reset("o/r#2@abc"), 1)
        self.assertEqual(self.brk.attempt("judge", "o/r#2@abc")[0], breaker.OK)

    def test_a_capped_loop_ends_budget(self) -> None:
        self.brk.spend("rework", "s1", 10.0)
        self.brk.spend("rework", "s1", 10.0)  # the same reading again adds nothing
        self.assertAlmostEqual(self.brk.spent("rework"), 10.0)
        self.assertEqual(self.brk.budget("rework")[0], breaker.OK)
        self.brk.spend("rework", "s1", 26.0)
        self.assertEqual(self.brk.budget("rework")[0], breaker.OVER_BUDGET)
        self.assertEqual(self.brk.budget("rework")[0], breaker.OVER_BUDGET)
        self.assertEqual(len(self.queue()), 1, "one wake a day, not one a pass")
        self.assertEqual(self.brk.report()[("rework", "budget")], 2)
        tomorrow = breaker.Breaker(self.env, now=self.brk.now() + 86400)
        self.assertEqual(tomorrow.budget("rework")[0], breaker.OK)

    def test_only_a_named_reason_ends_a_loop(self) -> None:
        with self.assertRaises(ValueError):
            self.brk.end("dispatch", "r1", "finished")

    def test_stuck_means_the_last_three_calls_are_one(self) -> None:
        def turn(sig: str) -> dict:
            return {"type": "assistant_message", "toolCalls": [{"name": "bash", "sig": sig}]}
        self.assertEqual(breaker.stuck_call([turn("a")] * 3), "bash")
        self.assertEqual(breaker.stuck_call([turn("a"), turn("a")]), "")
        self.assertEqual(breaker.stuck_call([turn("a"), turn("b"), turn("a")]), "")
        self.assertEqual(breaker.stuck_call([turn("a")] * 3 + [turn("b")]), "", "it moved on")

    def session(self, worktree: str, commands: list[str], usd: float = 0.0) -> None:
        rows = [{"type": "session", "version": 3, "id": "s-1", "timestamp": "2026-01-01T00:00:00Z", "cwd": worktree}]
        for n, command in enumerate(commands):
            rows.append({"type": "message", "id": f"a{n}", "parentId": None, "timestamp": "2026-01-01T00:00:01Z",
                         "message": {"role": "assistant", "model": "m", "provider": "p", "content": [
                             {"type": "toolCall", "id": f"c{n}", "name": "bash", "arguments": {"command": command}}],
                             "usage": {"input": 10, "output": 10, "cost": {"total": usd}}}})
        folder = self.tmp / "user/.pi/agent/sessions/w"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "s.jsonl").write_text("".join(json.dumps(r, separators=(",", ":")) + "\n" for r in rows))

    @unittest.skipUnless(NODE, "the session reader needs node")
    def test_an_errand_that_repeats_itself_is_stopped(self) -> None:
        import os
        self.env["PATH"] = os.environ["PATH"]
        self.brk = breaker.Breaker(self.env)
        self.session("/w/one", ["git status", "git status", "git status"])
        code, why = breaker.errand(self.brk, "rework-7-abc", "/w/one", "pi")
        self.assertEqual(code, breaker.STUCK, why)
        self.assertTrue(why.startswith("no progress"), why)
        self.assertEqual(len(self.queue()), 1)
        self.session("/w/one", ["git status", "git diff", "git log"])
        self.assertEqual(breaker.errand(self.brk, "rework-7-abc", "/w/one", "pi")[0], breaker.OK)
        self.session("/w/one", ["a", "b"], usd=20.0)
        self.assertEqual(breaker.errand(self.brk, "rework-7-abc", "/w/one", "pi")[0], breaker.OVER_BUDGET)


if __name__ == "__main__":
    unittest.main()
