#!/usr/bin/env python3
"""The collectors keep only the operator's own turns, drop secrets, and read only what is new (plan 355, step 1).
Every name, path and value here is invented (RULES/04)."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

DOOR = Path(__file__).resolve().parents[1] / "steer_collect.py"


def jl(path: Path, rows: list) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")


def claude(role: str, text, cwd="/w/app", **extra) -> dict:
    return {"type": role, "cwd": cwd, "sessionId": "s1", "timestamp": "2999-01-01T10:00:00Z",
            "message": {"role": role, "content": text}, **extra}


def pi(role: str, text: str) -> dict:
    return {"type": "message", "timestamp": "2999-01-01T10:00:00Z",
            "message": {"role": role, "content": [{"type": "text", "text": text}]}}


class Collect(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.user, self.home = t / "u", t / "home"
        self.cl = self.user / ".claude" / "projects" / "-w-app" / "s1.jsonl"
        self.pi = self.user / ".pi" / "agent" / "sessions" / "--w--" / "a.jsonl"
        self.home.mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def run_door(self) -> list:
        env = {**os.environ, "HOME": str(self.user), "YMIR_HOME": str(self.home), "YMIR_SEAT": "seat-a"}
        r = subprocess.run([sys.executable, str(DOOR)], env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        out = self.home / "hodd" / "memory" / "steers" / "seat-a.jsonl"
        return [json.loads(l) for l in out.read_text().splitlines()] if out.exists() else []

    def test_only_the_operators_own_turns(self):
        jl(self.cl, [
            claude("assistant", [{"type": "text", "text": "I will delete it."}]),
            claude("user", "no, keep it"),
            claude("user", "[from agent x · pane 1] do this"),
            claude("user", "[from the operator · voice] ship it"),
            claude("user", "<system-reminder>noise</system-reminder>"),
            claude("user", [{"type": "tool_result", "content": "output"}]),
            claude("user", "a sidechain line", isSidechain=True),
            claude("user", "a harness line", isMeta=True),
        ])
        rows = self.run_door()
        self.assertEqual([r["text"] for r in rows], ["no, keep it", "[from the operator · voice] ship it"])
        self.assertEqual(rows[0]["before"], "I will delete it.")
        self.assertEqual((rows[0]["tool"], rows[0]["machine"], rows[0]["session"]), ("claude", "seat-a", "s1"))

    def test_a_worker_brief_is_not_a_steer_and_vault_work_is_never_read(self):
        jl(self.cl, [claude("user", "build the thing", cwd="/w/app/.yggdrasil/e1"),
                     claude("user", "not like that", cwd="/w/app/.yggdrasil/e1")])
        jl(self.cl.parent / "v.jsonl", [claude("user", "secret client work", cwd="/w/confidential/x")])
        self.assertEqual([r["text"] for r in self.run_door()], ["not like that"])

    def test_a_turn_with_a_secret_is_dropped(self):
        fake = "ghp_" + "a1B2" * 9
        jl(self.pi, [pi("user", f"use this token {fake}"), pi("user", "password = hunter2hunter2"),
                     pi("user", "again, shorter answers")])
        rows = self.run_door()
        self.assertEqual([r["text"] for r in rows], ["again, shorter answers"])

    def test_only_what_is_new_is_read(self):
        jl(self.pi, [pi("user", "first")])
        self.assertEqual(len(self.run_door()), 1)
        self.assertEqual(len(self.run_door()), 1)
        jl(self.pi, [pi("user", "second")])
        self.assertEqual([r["text"] for r in self.run_door()], ["first", "second"])


if __name__ == "__main__":
    unittest.main()
