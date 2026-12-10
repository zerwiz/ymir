"""The helm guard (plan 343): every rule fires on its bad road and stays quiet on its door, in BOTH enforcers.

Enforcer `claude` is the PreToolUse command `bin/seat/harness-extensions-install.sh` wires, fed a payload on stdin.
Enforcer `pi` is `.pi/extensions/helm-guard.ts` loaded in node with a fake `pi`, its `tool_call` handler called.
The session is made the helm by writing a fake arm lease that names the enforcer's own parent process.
"""

import atexit
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "bin" / "seat" / "harness-extensions-install.sh"

def extension_file():
    """The extension on disk. A Yggdrasil worktree leaves .pi/extensions out (RULES/13), so there
    it is read from git into a throwaway tree that sees the same bin/."""
    path = ROOT / ".pi" / "extensions" / "helm-guard.ts"
    if path.is_file():
        return path
    shown = subprocess.run(["git", "-C", str(ROOT), "show", ":.pi/extensions/helm-guard.ts"], capture_output=True)
    if shown.returncode:
        return path
    tree = Path(tempfile.mkdtemp(prefix="helm-guard-ext-"))
    atexit.register(shutil.rmtree, tree, True)
    (tree / ".pi" / "extensions").mkdir(parents=True)
    (tree / "bin").symlink_to(ROOT / "bin")
    copy = tree / ".pi" / "extensions" / "helm-guard.ts"
    copy.write_bytes(shown.stdout)
    return copy


EXTENSION = extension_file()
TABLE = ROOT / "bin" / "gates" / "checks" / "helm-guard.rules.json"

PLANS = "{home}/svartalfaheim/acme/projects/demo/plans"

# rule id -> (bad commands, the quiet commands: the door and the harmless neighbours)
CASES = {
    "raw-seat": (
        [
            "claude",
            "claude --model sonnet -p 'do the work'",
            "cd /tmp && pi -p 'do the work'",
            "env FOO=1 nohup ~/.npm-global/bin/claude --dangerously-skip-permissions &",
            "bash bin/seat/herdr-run.sh run worker -- claude -p hi",
            "bin/seat/herdr-run.sh run worker pi",
            "bash -lc 'claude -p hi'",
        ],
        [
            "bash bin/agents/eindri-start.sh 'do the work' --project demo --id errand-1",
            "claude --version",
            "claude mcp list",
            "pi --list-models",
            "which claude pi",
            "grep -rn claude bin/",
            "bin/seat/herdr-run.sh run tests -- npm test",
        ],
    ),
    "hand-worktree": (
        ["bash bin/forge/yggdrasil.sh create demo-branch", "bin/forge/yggdrasil.sh create x --repo y"],
        ["bash bin/forge/yggdrasil.sh list", "bash bin/agents/eindri-start.sh 'x' --project demo --id errand-1"],
    ),
    "hand-plan": (
        [
            f"cat > {PLANS}/405-new-thing.md <<'EOF'\n# Plan 405\nEOF",
            f"cp /tmp/draft.md {PLANS}/405-new-thing.md",
            f"cd {PLANS} && echo '# x' | tee 405-new-thing.md",
            f"touch {PLANS}/405-new-thing.md",
        ],
        [
            "bash bin/records/plan.sh new new-thing --title 'A thing' --realm acme --project demo",
            f"echo '- changed' >> {PLANS}/343-existing.md",
            f"cat {PLANS}/343-existing.md",
            "echo x > /tmp/405-notes.md",
        ],
    ),
    "git-push": (
        [
            "git push",
            "git -C /tmp/repo push origin HEAD",
            "git add a && git commit -m x && git push -u origin eindri/x",
            "echo $(git push)",
            'echo "$(git push)"',
            "if true; then git push; fi",
            "timeout 60 git push",
        ],
        [
            "git status",
            "git log --grep push",
            "git commit -m 'never git push from the helm'",
            "echo 'git push'",
            "# git push\ngit status",
            "git commit -m \"$(cat <<'EOF'\nfix: the helm's road\ngit push is refused\nEOF\n)\"",
            "bash bin/vault/home-sync.sh ship 'note' a.md",
        ],
    ),
    "gh-pr-create": (
        ["gh pr create --fill", "gh -R o/r pr create --title x"],
        ["gh pr list", "gh pr view 12", "bash bin/agents/eindri-start.sh 'open the PR' --project demo --id ship-1"],
    ),
    "gh-pr-merge": (
        ["gh pr merge 12 --squash", "gh pr merge --auto 12 -R o/r"],
        ["gh pr checks 12", "bash bin/forge/ship.sh 12"],
    ),
    "hand-unit": (
        [
            "systemctl --user enable demo.service",
            "systemctl --user edit demo.service",
            "systemctl --user --now enable demo.timer",
            "cp demo.service ~/.config/systemd/user/",
            "echo '[Unit]' > $HOME/.config/systemd/user/demo.service",
            "tee ${HOME}/.config/systemd/user/demo.service < demo.service",
            "sed -i s/a/b/ ~/.config/systemd/user/demo.service",
        ],
        [
            "bash bin/fleet/fleet-ensure.sh ensure",
            "systemctl --user status demo.service",
            "systemctl --user list-units",
            "cat ~/.config/systemd/user/demo.service",
            "cp ~/.config/systemd/user/demo.service /tmp/",
        ],
    ),
    "hand-serve": (
        ["tailscale serve --bg 4600", "sudo tailscale serve --https=443 localhost:80", "tailscale serve reset"],
        ["bash bin/fleet/fleet-ensure.sh ensure", "tailscale serve status", "tailscale status"],
    ),
    "remote-typing": (
        [
            "ssh peer hdr pane send-text w1:p1 'hello'",
            "ssh -o BatchMode=yes peer \"~/.local/bin/herdr pane send-text w1:p1 hi\"",
        ],
        ["bash bin/fleet/fleet-tell.sh peer 'hello'", "ssh peer herdr agent list"],
    ),
    "global-npm": (
        ["npm i -g thing", "npm install --global thing", "npm -g add thing", "sudo npm install -g thing"],
        ["npm install", "npm i thing", "npm ls -g", "bash bin/engine/ymir-install.sh"],
    ),
}

PI_DRIVER = """
import { writeFileSync } from 'node:fs';
const [extension, leaseFile, leaseMode, input] = process.argv.slice(2);
if (leaseMode === 'self') writeFileSync(leaseFile, `pid=1 session=${process.pid} state=x\\n`);
const handlers = [];
const notices = [];
const factory = (await import(extension)).default;
factory({ on: (name, fn) => { if (name === 'tool_call') handlers.push(fn); } });
const ctx = { cwd: process.env.GUARD_CWD, ui: { notify: (text) => notices.push(text) } };
let result = {};
for (const fn of handlers) {
  result = (await fn({ type: 'tool_call', ...JSON.parse(input) }, ctx)) || {};
  if (result.block) break;
}
process.stdout.write(JSON.stringify({ handlers: handlers.length, notices, ...result }));
"""


def hook_command():
    """The exact command the installer seats as Claude's hook."""
    found = re.search(r"^HELM_GUARD_CMD = '(.*)'$", INSTALLER.read_text(), re.M)
    assert found, "the installer wires no helm guard hook"
    return found.group(1)


def typescript_runner():
    """node where it can read TypeScript (some distro builds cannot), else bun."""
    probe = shutil.which("node") and subprocess.run(
        ["node", "-p", "process.features.typescript || ''"], capture_output=True, text=True
    )
    if probe and probe.stdout.strip() in ("strip", "transform"):
        return ["node", "--no-warnings"]
    if probe and shutil.which("bun") is None:
        return ["node", "--experimental-strip-types", "--no-warnings"]
    return ["bun"]


class Seat:
    """A throwaway home with a lease, an existing plan and a Runes ledger."""

    def __init__(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="helm-guard-"))
        self.home = self.tmp / "home"
        self.state = self.home / "state"
        self.state.mkdir(parents=True)
        (self.home / "hodd" / "memory").mkdir(parents=True)
        plans = Path(PLANS.format(home=self.home))
        plans.mkdir(parents=True)
        (plans / "343-existing.md").write_text("# Plan 343\n")
        self.lease = self.state / ".arm.lease"
        self.driver = self.tmp / "driver.mjs"
        self.driver.write_text(PI_DRIVER)

    def env(self, **extra):
        env = {
            k: v
            for k, v in os.environ.items()
            if not k.startswith(("YMIR_", "BROKK_", "RODD_")) and k != "CLAUDE_PROJECT_DIR"
        }
        env.update(
            YMIR_HOME=str(self.home),
            YMIR_STATE_DIR=str(self.state),
            YMIR_RUNTIME=str(ROOT),
            GUARD_CWD=str(self.tmp),
        )
        env.update(extra)
        return env

    def runes(self):
        return "".join(p.read_text(errors="replace") for p in self.home.rglob("runes*") if p.is_file())

    def close(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


def claude(seat, tool, tool_input, helm=True, env=None):
    """(blocked, text) from the Claude hook."""
    seat.lease.write_text(f"pid=1 session={os.getpid() if helm else 999999999} state=x\n")
    payload = json.dumps({"tool_name": tool, "tool_input": tool_input, "cwd": str(seat.tmp)})
    run = subprocess.run(
        ["bash", "-c", hook_command()], input=payload, capture_output=True, text=True, env=seat.env(**(env or {})), timeout=60
    )
    assert run.returncode in (0, 2), f"hook exited {run.returncode}: {run.stderr}"
    return run.returncode == 2, run.stderr + run.stdout


def pi(seat, tool, tool_input, helm=True, env=None):
    """(blocked, text) from the pi extension."""
    assert EXTENSION.is_file(), f"the pi extension is missing: {EXTENSION}"
    seat.lease.write_text("pid=1 session=999999999 state=x\n")
    run = subprocess.run(
        [
            *typescript_runner(),
            str(seat.driver),
            str(EXTENSION),
            str(seat.lease),
            "self" if helm else "other",
            json.dumps({"toolName": tool, "input": tool_input}),
        ],
        capture_output=True,
        text=True,
        env=seat.env(**(env or {})),
        timeout=60,
    )
    assert run.returncode == 0, run.stderr
    out = json.loads(run.stdout)
    assert out["handlers"] == 1, "the extension registered no tool_call handler"
    return bool(out.get("block")), (out.get("reason") or "") + " ".join(out["notices"])


ENFORCERS = {"claude": (claude, "Bash", "Write"), "pi": (pi, "bash", "write")}


class Base(unittest.TestCase):
    def setUp(self):
        self.seat = Seat()
        self.addCleanup(self.seat.close)

    def fill(self, command):
        return command.replace("{home}", str(self.seat.home))


class Rules(Base):
    """Generated below: one test per rule per enforcer."""

    def test_every_rule_in_the_table_has_cases(self):
        rules = {r["id"]: r for r in json.loads(TABLE.read_text())["rules"]}
        self.assertEqual(set(rules), set(CASES))
        for rule in rules.values():
            self.assertTrue(rule["door"], rule["id"])


def make_fires(rule, enforcer):
    def test(self):
        call, bash, _ = ENFORCERS[enforcer]
        door = next(r["door"] for r in json.loads(TABLE.read_text())["rules"] if r["id"] == rule)
        for command in CASES[rule][0]:
            with self.subTest(command=command):
                blocked, text = call(self.seat, bash, {"command": self.fill(command)})
                self.assertTrue(blocked, f"not refused: {command!r} {text}")
                self.assertIn(rule, text)
                self.assertIn(door, text)

    return test


def make_quiet(rule, enforcer):
    def test(self):
        call, bash, _ = ENFORCERS[enforcer]
        for command in CASES[rule][1]:
            with self.subTest(command=command):
                blocked, text = call(self.seat, bash, {"command": self.fill(command)})
                self.assertFalse(blocked, f"refused: {command!r} {text}")

    return test


for _rule in CASES:
    for _enforcer in ENFORCERS:
        _name = f"{_rule}_{_enforcer}".replace("-", "_")
        setattr(Rules, f"test_fires_{_name}", make_fires(_rule, _enforcer))
        setattr(Rules, f"test_quiet_{_name}", make_quiet(_rule, _enforcer))


class WhoIsGuarded(Base):
    def test_an_eindri_passes_in_both(self):
        env = {"BROKK_MACHINE_STATE_DIR": str(self.seat.tmp / "seats" / "errand-1"), "YMIR_ERRAND_ID": "errand-1"}
        for name, (call, bash, _) in ENFORCERS.items():
            with self.subTest(name):
                self.assertFalse(call(self.seat, bash, {"command": "git push"}, helm=False, env=env)[0])

    def test_no_lease_means_no_helm(self):
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "git push"}})
        run = subprocess.run(
            ["bash", "-c", hook_command()], input=payload, capture_output=True, text=True, env=self.seat.env()
        )
        self.assertEqual(run.returncode, 0, run.stderr)

    def test_a_worker_harness_under_the_helm_is_not_the_helm(self):
        """A headless worker is a child of the helm's process; its own harness process is the session."""
        fake = self.seat.tmp / "claude"
        fake.symlink_to(shutil.which("bash"))
        self.seat.lease.write_text(f"pid=1 session={os.getpid()} state=x\n")
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "git push"}})
        run = subprocess.run(
            [str(fake), "-c", 'bash -c "$0"; exit $?', hook_command()],
            input=payload,
            capture_output=True,
            text=True,
            env=self.seat.env(),
        )
        self.assertEqual(run.returncode, 0, run.stderr)

    def test_the_arm_role_sidecar_also_names_the_helm(self):
        self.seat.lease.write_text("pid=1 session=none state=x\n")
        (self.seat.state / ".arm.role").write_text(f"role=claude session={os.getpid()}\n")
        payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "git push"}})
        run = subprocess.run(
            ["bash", "-c", hook_command()], input=payload, capture_output=True, text=True, env=self.seat.env()
        )
        self.assertEqual(run.returncode, 2, run.stderr)

    def test_a_machine_without_the_pin_is_not_stopped(self):
        run = subprocess.run(
            ["bash", "-c", hook_command()],
            input="{}",
            capture_output=True,
            text=True,
            env=self.seat.env(YMIR_RUNTIME=str(self.seat.tmp / "none")),
        )
        self.assertEqual(run.returncode, 0, run.stderr)


class WriteTools(Base):
    def test_write_tool_may_not_open_a_new_numbered_plan_or_a_unit(self):
        plans = PLANS.format(home=self.seat.home)
        unit = str(Path.home() / ".config/systemd/user/demo.service")
        for name, (call, _, write) in ENFORCERS.items():
            key = "file_path" if name == "claude" else "path"
            for path, expected in (
                (f"{plans}/405-new.md", True),
                (unit, True),
                (f"{plans}/343-existing.md", False),
                (f"{self.seat.tmp}/notes.md", False),
            ):
                with self.subTest(enforcer=name, path=path):
                    self.assertEqual(call(self.seat, write, {key: path})[0], expected)


class Override(Base):
    def test_an_override_passes_loudly_and_is_written_to_runes(self):
        for name, (call, bash, _) in ENFORCERS.items():
            for how in ("inline", "env"):
                reason = f"emergency-{name}-{how}"
                command = f"YMIR_GUARD_OVERRIDE={reason} git push" if how == "inline" else "git push"
                env = {"YMIR_GUARD_OVERRIDE": reason} if how == "env" else None
                with self.subTest(enforcer=name, how=how):
                    blocked, text = call(self.seat, bash, {"command": command}, env=env)
                    self.assertFalse(blocked, text)
                    self.assertIn("OVERRIDDEN", text)
                    self.assertIn(reason, self.seat.runes())

    def test_an_empty_reason_is_no_override(self):
        for name, (call, bash, _) in ENFORCERS.items():
            with self.subTest(name):
                self.assertTrue(call(self.seat, bash, {"command": "YMIR_GUARD_OVERRIDE= git push"})[0])

    def test_an_override_covers_only_its_own_command(self):
        blocked, _ = claude(self.seat, "Bash", {"command": "YMIR_GUARD_OVERRIDE=why git push; gh pr merge 1"})
        self.assertTrue(blocked)

    def test_an_override_that_cannot_be_recorded_is_refused(self):
        env = {"YMIR_GUARD_RUNES": str(self.seat.tmp / "no-such-door")}
        blocked, text = claude(self.seat, "Bash", {"command": "YMIR_GUARD_OVERRIDE=why git push"}, env=env)
        self.assertTrue(blocked)
        self.assertIn("could not be written to Runes", text)


if __name__ == "__main__":
    unittest.main()
