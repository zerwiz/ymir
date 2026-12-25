"""The wards fix 1 of plan 459 must not loosen, tested before the profile is widened.

Plan 459 found that 458 of 2,107 failed tool calls in 30 days were Claude refusing a command under `dontAsk`,
and proposed widening the seat profiles. Its council (2026-12-25) asked for two fixture tests first, so that a
widening can never open what the wards close:

1. A seat's extra directories never reach a SIBLING seat: no worktree but its own, no seat state dir but its
   own, no shared root (`.yggdrasil`, `seats/`, `$HOME`) in either profile or in the rendered seat.
2. An assignment in front of the command (`BROKK_STATE_OVERRIDE=… git commit -a`, the judge's own shape) does
   not slip past the deny rules: the profile's prefix rules `Bash(git commit -a:*)` miss it, so the push guard
   (the hook every seat carries) judges the command's own arguments and refuses a commit of unnamed files.

Each decision is the whole seat's, as in test_push_guard: the deny rules as Claude Code matches them, then the
guard run as the hook runs it.
"""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import claude_seat, harness, push_guard
from ymir_runtime.tests.test_push_guard import _matches

UNNAMED_COMMITS = (
    "BROKK_STATE_OVERRIDE=/tmp/s git commit -am 'wip'",
    "BROKK_STATE_OVERRIDE=/tmp/s git add -A && git commit -m wip",
    "BROKK_STATE_OVERRIDE=/tmp/s bin/agents/eindri-acclaim.sh x --terminal done; git commit -a -m done",
    "S=/tmp/s; R=/tmp/r git add . && git commit -m x",
    "env YMIR_HOME=/tmp/h git commit --all -m x",
    "git -C /tmp/w add --all",
    "git add -- .",
    "git commit -m x -a",
    "cd /tmp/w && git add -A",
    "bash -c 'X=1 git commit -am x'",
)

NAMED_COMMITS = (
    "BROKK_STATE_OVERRIDE=/tmp/s git add bin/x.sh docs/fixes/a/b.md && git commit -m 'fix: x'",
    "git commit -m '-a is a flag we never use'",
    "git commit --amend --no-edit",
    "git add -p bin/x.sh",
    "git commit -m x -- bin/x.sh",
    "git add docs/",
)


class UnnamedCommitTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)

    def seat(self, role: str | None) -> dict:
        profile = harness.claude_worker_profile(None, role)
        return claude_seat.settings(profile, self._tmp.name, {"HOME": self._tmp.name})

    def decide(self, seat: dict, command: str) -> str:
        if any(_matches(rule, command) for rule in seat["permissions"]["deny"]):
            return "deny"
        hook = seat["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": command}})
        done = subprocess.run(["bash", "-c", hook], input=payload, capture_output=True, text=True, timeout=30)
        return "deny" if done.returncode == 2 else "allow"

    def test_the_prefix_rules_alone_miss_an_assignment_in_front(self) -> None:
        # Why the guard is needed: this is the gap, stated as a fact about the shipped deny list.
        deny = self.seat(None)["permissions"]["deny"]
        self.assertTrue(any(_matches(r, "git commit -am x") for r in deny))
        self.assertFalse(any(_matches(r, "BROKK_STATE_OVERRIDE=/tmp/s git commit -am x") for r in deny))

    def test_a_commit_of_unnamed_files_is_refused_in_every_seat(self) -> None:
        for role in (None, "forseti"):
            seat = self.seat(role)
            for command in UNNAMED_COMMITS:
                with self.subTest(role=role or "worker", command=command):
                    self.assertNotEqual(push_guard.judge(command), "")
                    self.assertEqual(self.decide(seat, command), "deny")

    def test_a_commit_of_named_files_still_runs(self) -> None:
        seat = self.seat(None)
        for command in NAMED_COMMITS:
            with self.subTest(command):
                self.assertEqual(push_guard.judge(command), "")
                self.assertEqual(self.decide(seat, command), "allow")


class NoSiblingRootTest(unittest.TestCase):
    """Whatever directories a profile or a seat adds, each is inside this seat's own worktree or state dir."""

    SHARED = (".yggdrasil", "/seats", "/.local/state/ymir")

    def dirs(self, doc: dict) -> list[str]:
        perms = doc.get("permissions") or {}
        return [str(d) for d in (perms.get("additionalDirectories") or [])]

    def test_the_shipped_profiles_name_no_shared_root(self) -> None:
        for role in (None, "forseti"):
            raw = json.loads(harness.claude_worker_profile(None, role).read_text(encoding="utf-8"))
            for d in self.dirs(raw):
                with self.subTest(role=role or "worker", dir=d):
                    self.assertNotIn(d.rstrip("/"), ("~", "$HOME", "/", "/home", "/tmp"))
                    for shared in self.SHARED:
                        self.assertFalse(d.rstrip("/").endswith(shared), f"{d} is a root shared by every seat")

    def test_a_rendered_seat_reaches_no_sibling(self) -> None:
        with tempfile.TemporaryDirectory() as home:
            root = Path(home)
            mine = root / "repo" / ".yggdrasil" / "errand-a"
            sibling = root / "repo" / ".yggdrasil" / "errand-b"
            state = root / ".local" / "state" / "ymir" / "seats"
            for p in (mine, sibling, state / "errand-a", state / "errand-b"):
                p.mkdir(parents=True)
            env = {"HOME": home, "TMPDIR": str(state / "errand-a" / "tmp")}
            for role in (None, "forseti"):
                seat = claude_seat.settings(harness.claude_worker_profile(None, role), mine, env)
                for d in self.dirs(seat):
                    with self.subTest(role=role or "worker", dir=d):
                        real = Path(d.replace("~", home, 1)).resolve()
                        own = (mine.resolve(), (state / "errand-a").resolve())
                        self.assertTrue(any(real == o or o in real.parents for o in own),
                                        f"{d} reaches beyond this seat's own worktree and state dir")
                        for other in (sibling.resolve(), (state / "errand-b").resolve()):
                            self.assertFalse(real == other or other in real.parents or real in other.parents,
                                             f"{d} opens a sibling seat")


class EngineRoadRoleTest(unittest.TestCase):
    """The engine road seats a judge with the judge profile (plan 459, found in the re-cut).

    Judge seats launched by the engine wrote `<data>/<id>/prompt.claude-settings.json` from the WORKER profile,
    because neither einherjar-spawn.sh nor build_launch_command carried the role. The worker profile denies
    `Bash(*judge-merge.sh*)`, so a judge was refused even a `grep` of the file under review: 175 of the 176
    refusals naming judge-merge.sh in 30 days were in judge seats.
    """

    def launch(self, role: str) -> dict:
        with tempfile.TemporaryDirectory() as d:
            brief = Path(d) / "prompt.md"
            brief.write_text("brief\n", encoding="utf-8")
            selection = harness.resolve(harness="claude", model="sonnet", catalog=lambda: [])
            line = harness.build_launch_command(selection, str(brief), None, role=role)
            merged = brief.with_suffix(".claude-settings.json")
            self.assertIn(str(merged), line)
            return json.loads(merged.read_text(encoding="utf-8"))

    def test_a_judge_on_the_engine_road_gets_the_judge_profile(self) -> None:
        seat = self.launch("forseti")
        self.assertFalse(any("judge-merge" in r for r in seat["permissions"]["deny"]))
        self.assertIn("Bash(bin/forge/judge-merge.sh:*)", seat["permissions"]["allow"])

    def test_a_worker_on_the_engine_road_keeps_the_worker_profile(self) -> None:
        for role in ("", "sindri"):
            with self.subTest(role=role or "none"):
                seat = self.launch(role)
                self.assertIn("Bash(*judge-merge.sh*)", seat["permissions"]["deny"])

    def test_the_spawn_hands_the_role_to_the_engine(self) -> None:
        spawn = (Path(__file__).resolve().parents[3] / "bin" / "agents" / "einherjar-spawn.sh").read_text(encoding="utf-8")
        self.assertIn('engine_args+=(--role "$SEAT_ROLE")', spawn)


if __name__ == "__main__":
    unittest.main()
