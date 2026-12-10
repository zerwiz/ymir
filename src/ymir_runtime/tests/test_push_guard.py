"""The refused pushes of the 2026-12-10 agent audits, replayed against the shipped worker seat.

Each command below has the shape of one the harness refused in a real session; the branch,
repository and paths are renamed. A decision is the whole seat's: the profile's deny rules,
as Claude Code reads them (a wildcard over the whole command line), and then the push guard
that the profile installs as a hook, run as the hook runs it.
"""

from __future__ import annotations

import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import claude_seat, harness, push_guard

# The two rules that refused them, as the profile held them before.
OLD_RULES = ("Bash(*git push* main *)", "Bash(*git push* main)", "Bash(*git push* master *)", "Bash(*gh*pr*merge *)")

REFUSED_BEFORE = {
    "push, then open the PR against main": (
        "git diff --quiet && echo clean; git push -u origin eindri/errand-page 2>&1 | tail -2; "
        "gh pr create --fill --base main 2>&1 | tail -2; gh pr view --json url -q .url"
    ),
    "a PR body that says merge": (
        'git push -q origin HEAD:refs/heads/scenes-first 2>&1 | tail -2; gh pr create --base preview '
        '--head scenes-first --title "voice: scenes first" --body "Builds on #82 (merge that first)."'
    ),
    "a PR against master": (
        "cd /tmp/w && git push -q -u origin eindri/counts 2>&1 | tail -3 && gh pr create --repo o/r "
        "--base master --head eindri/counts --title counts --body-file notes.md"
    ),
    "a PR body in a heredoc": (
        "git push -u origin eindri/x\ngh pr create --base main --title t --body \"$(cat <<'EOF'\n"
        "Do not git push origin main; the reviewer will merge it.\nEOF\n)\""
    ),
}

STILL_REFUSED = (
    "git push origin main",
    "git push upstream main",
    "cd x && git push -q origin HEAD:main",
    "git -C /tmp/w push origin eindri/x:refs/heads/main",
    "git push origin +master",
    "git push --all origin",
    "git push --mirror origin",
    "git push --repo origin main",
    "git push --repo=origin main",
    "timeout 120 git push upstream main 2>&1 | tail -1",
    "bash -c 'git push upstream main'",
    "echo ok\ngit push upstream master",
    "gh pr merge 12 --squash",
    "gh pr --repo=owner/repo merge",
    "gh -R owner/repo pr merge 12",
    "gh pr -R owner/repo merge 12 --admin",
    'echo "$(gh pr merge 12)"',
)

# The guard's own reading of the command, without the profile's wildcards over the whole line:
# each of these was allowed by the guard alone on head b45299b, so the deny list masked it.
GUARD_REFUSED = (
    "git push --repo origin main",
    "git push --repo=origin main",
    "git push --repo=upstream HEAD:main",
    "`git push origin main`",
    "echo `git push origin main`",
    "sudo -u x git push origin main",
    "sudo -E -u root git push upstream master",
    "sudo --user=root git push origin main",
    "env -i git push origin main",
    "time -p git push origin main",
    # the judge's fifth review: the wrapper is not a list of names — `nice` is not in _WRAPPERS,
    # and neither is `doas`, `flock`, `taskset`, `chrt`, `xargs`, `watch` or `systemd-run`
    "nice git push origin main",
    "nice -n 5 git push upstream main",
    "ionice -c3 git push origin main",
    "doas git push origin main",
    "flock /tmp/push.lock git push origin main",
    "taskset 0x1 git push origin main",
    "chrt -f 50 git push origin main",
    "xargs git push origin main",
    "watch -n1 git push origin main",
    "systemd-run --user git push origin main",
    "nice xargs gh pr merge 12",
    # git resolves `heads/main` to `refs/heads/main`
    "git push origin HEAD:heads/main",
    # `-c -- 'cmd'`: the `--` ends the shell's own options, not the command
    "bash -c -- 'git push origin main'",
    "nice bash -c -- 'git push upstream main'",
)

GUARD_ALLOWED = (
    "git push --repo origin eindri/x",
    "git push --repo=origin eindri/x",
    "sudo -u x git push origin eindri/x",
    "sudo -u x git push -u origin eindri/x",
    "echo `git push origin eindri/x`",
    "nice -n 5 git push -u origin eindri/x",
    "doas git push origin eindri/x",
    "xargs git log --oneline -1",
    "watch -n1 git status --short",
    "bash -c -- 'git push origin eindri/x'",
    "git push origin eindri/heads-fix",
    "timeout 120 git push -u origin eindri/x 2>&1 | tail -1",
    "git commit -m 'never git push origin main'",
    "git push origin eindri/main-fix",
)


def _matches(rule: str, command: str) -> bool:
    if not (rule.startswith("Bash(") and rule.endswith(")")):
        return False
    pattern = rule[5:-1]
    if pattern.endswith(":*") and "*" not in pattern[:-2]:
        return command.startswith(pattern[:-2])
    body = ".*".join(re.escape(part) for part in pattern.replace(":*", "*").split("*"))
    return re.fullmatch(body, command, re.S) is not None


class ReplayTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        profile = harness.claude_worker_profile(None)
        self.seat = claude_seat.settings(profile, self._tmp.name, {"HOME": self._tmp.name})
        self.deny = self.seat["permissions"]["deny"]
        self.hook = self.seat["hooks"]["PreToolUse"][0]["hooks"][0]["command"]

    def decide(self, command: str) -> str:
        if any(_matches(rule, command) for rule in self.deny):
            return "deny"
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": command}})
        done = subprocess.run(["bash", "-c", self.hook], input=payload, capture_output=True, text=True, timeout=30)
        return "deny" if done.returncode == 2 else "allow"

    def test_each_replayed_push_was_refused_by_the_old_rules(self) -> None:
        for name, command in REFUSED_BEFORE.items():
            with self.subTest(name):
                self.assertTrue(any(_matches(rule, command) for rule in OLD_RULES))

    def test_each_replayed_push_now_passes_the_seat(self) -> None:
        for name, command in REFUSED_BEFORE.items():
            with self.subTest(name):
                self.assertEqual(self.decide(command), "allow")

    def test_the_forbidden_moves_stay_refused(self) -> None:
        for command in STILL_REFUSED:
            with self.subTest(command):
                self.assertEqual(self.decide(command), "deny")

    def test_text_is_not_a_command(self) -> None:
        for command in ('git commit -m "never git push origin main"', "grep -rn 'x' docs",
                        "git push origin eindri/main-fix", "git fetch origin main && git push -u origin eindri/x"):
            with self.subTest(command):
                self.assertEqual(push_guard.judge(command), "")

    def test_the_guard_alone_refuses_what_the_deny_list_masked(self) -> None:
        # the judge of #1035: `--repo`, backticks and sudo's options reached main while the
        # profile's wildcards, not the guard, were what refused the plain spelling
        for command in GUARD_REFUSED:
            with self.subTest(command):
                self.assertNotEqual(push_guard.judge(command), "")
                self.assertEqual(self.decide(command), "deny")

    def test_the_guard_alone_still_passes_the_errands_own_push(self) -> None:
        for command in GUARD_ALLOWED:
            with self.subTest(command):
                self.assertEqual(push_guard.judge(command), "")
                if command.startswith("sudo"):
                    continue  # the profile denies sudo itself; the push it carries is still read here
                self.assertEqual(self.decide(command), "allow")

    def test_broken_quoting_opens_nothing(self) -> None:
        self.assertNotEqual(push_guard.judge('git push upstream main "'), "")

    def test_the_raw_profile_carries_the_guard_too(self) -> None:
        for role in ("sindri", "forseti"):
            with self.subTest(role):
                raw = json.loads(harness.claude_worker_profile(None, role).read_text(encoding="utf-8"))
                self.assertIn("push_guard.py", raw["hooks"]["PreToolUse"][0]["hooks"][0]["command"])

    def test_a_missing_guard_allows_and_never_blocks(self) -> None:
        raw = json.loads(harness.claude_worker_profile(None).read_text(encoding="utf-8"))
        hook = raw["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        done = subprocess.run(["bash", "-c", hook], input="{}", capture_output=True, text=True,
                              env={"HOME": str(Path(self._tmp.name)), "PATH": "/usr/bin:/bin"}, timeout=30)
        self.assertEqual(done.returncode, 0)


if __name__ == "__main__":
    unittest.main()
