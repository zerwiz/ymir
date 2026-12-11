"""A failing gate keeps the phase failed — proved on the stamped engine itself.

The model is faked; everything else is real: the config load, `run.phase`,
`ph.call`, the gate, the trace db, and the verdict the factory road reports from.
The engine's libraries come through uv; without uv the test says so and skips.

The second class covers the commit phase's one measured fault: an agent that
commits its own work used to fail the run (`c70e09b8`). It needs no uv — the
git helper is stdlib only.
"""

from __future__ import annotations

import ast
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

DRIVER = textwrap.dedent(
    """
    import json, sqlite3, sys
    from pathlib import Path

    root, work = Path(sys.argv[1]), Path(sys.argv[2])
    sys.path[:0] = [str(root / "smidja"), str(root / "src")]
    from smidja_modules import agent_pi, agents, gates, session
    from smidja_modules.data_types import AgentCall, GenericOutput, PhaseParams, PiResult
    from ymir_runtime import factory

    (work / "p.md").write_text("{{prompt}}")
    (work / "c.yaml").write_text(json.dumps({
        "defaults": {"coding_agent": "pi", "model": "p/m", "data_dir": str(work / "data")},
        "observability": {"db": str(work / "s.db")},
        "agents": [{"name": "builder", "purpose": "build",
                    "prompt_engineering": {"system": str(work / "p.md"), "user": str(work / "p.md")}}],
    }))
    claimed = sys.argv[3]
    agent_pi.resolve_model = lambda pattern: ("p", "m")
    agent_pi.run = lambda request, **_: PiResult(
        session_id=request.session_id, returncode=0,
        text=json.dumps({"status": "success", "summary": "done", "artifacts": [claimed]}))

    cfg = agents.load_config(str(work / "c.yaml"))
    run = session.ensure(cfg, "gate0001")
    try:
        with run.phase(PhaseParams(name="build", kind="agent", owner="builder",
                                   description="Claim a file and let the gate open it")) as ph:
            ph.call(AgentCall(output_type=GenericOutput, prompt="x", gates=[gates.artifacts_exist]))
    except Exception as exc:
        print("raised", type(exc).__name__)
    run.finish()
    db = sqlite3.connect(work / "s.db")
    print("phase", db.execute("select status from phases where name='build'").fetchone()[0])
    print("session", db.execute("select status from sessions").fetchone()[0])
    print("gate", db.execute("select passed from gate_results").fetchone()[0])
    print("why", factory.verdict(work / "s.db", "gate0001").why)
    """
)


@unittest.skipUnless(shutil.which("uv") and shutil.which("git"), "needs uv and git")
class FailingGate(unittest.TestCase):
    def drive(self, claimed: str) -> str:
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            subprocess.run(["git", "init", "-q", str(work)], check=True)
            (work / "real.txt").write_text("here\n")
            (work / "driver.py").write_text(DRIVER)
            argv = ["uv", "run", "--with", "pydantic", "--with", "pyyaml", "--with", "python-dotenv",
                    "--with", "rich", "python", str(work / "driver.py"), str(ROOT), str(work),
                    str(work / claimed)]
            env = {**os.environ, "SMIDJA_FALLBACK_MODEL_PI": ""}
            done = subprocess.run(argv, cwd=work, env=env, capture_output=True, text=True, timeout=300)
            self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
            return done.stdout

    def test_a_claim_the_gate_cannot_open_keeps_the_phase_failed(self):
        out = self.drive("never-written.txt")
        self.assertIn("raised GateFailure", out)
        self.assertIn("phase fail", out)
        self.assertIn("session fail", out)
        self.assertIn("gate 0", out)
        self.assertIn("gate artifacts_exist failed in phase build", out)

    def test_a_true_claim_earns_the_phase(self):
        out = self.drive("real.txt")
        self.assertNotIn("raised", out)
        self.assertIn("phase success", out)
        self.assertIn("gate 1", out)


class LandedCommit(unittest.TestCase):
    """A commit the agent already made is named, not failed; a phase that produced nothing still fails."""

    def git(self, cwd, *args):
        return subprocess.run(["git", "-c", "user.name=smithy", "-c", "user.email=smithy@example.invalid",
                               *args], cwd=cwd, capture_output=True, text=True, check=True).stdout.strip()

    def test_a_commit_the_agent_already_made_is_named_not_failed(self):
        sys.path.insert(0, str(ROOT / "smidja"))
        try:
            from smidja_modules import git_helper
        finally:
            sys.path.pop(0)
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            self.git(repo, "init", "-q")
            (repo / "a.txt").write_text("one\n")
            self.git(repo, "add", "-A")
            self.git(repo, "commit", "-qm", "baseline")
            # the builder's own habit, measured on run c70e09b8: it commits before the commit phase runs
            (repo / "b.txt").write_text("two\n")
            self.git(repo, "add", "-A")
            self.git(repo, "commit", "-qm", "the agent's own commit")
            # git_helper runs git in the PROCESS cwd, as the smithy does: a run happens at the repo root
            here = os.getcwd()
            os.chdir(repo)
            try:
                since = self.git(repo, "rev-parse", "HEAD~1")   # HEAD before the agent phase
                sha, note = git_helper.commit_all_or_landed("the phase's message", since=since)
            finally:
                os.chdir(here)
            self.assertEqual(sha, self.git(repo, "rev-parse", "--short", "HEAD"))
            self.assertIn("already committed by the agent", note)
            self.assertEqual(self.git(repo, "log", "--format=%s", "-2").splitlines()[0],
                             "the agent's own commit", "the agent's words survive; no empty commit is stacked")
            # a clean tree that did NOT move since the agent phase is a phase that produced nothing
            os.chdir(repo)
            try:
                with self.assertRaises(RuntimeError):
                    git_helper.commit_all_or_landed("the phase's message", since=self.git(repo, "rev-parse", "HEAD"))
            finally:
                os.chdir(here)


class FallbackModel(unittest.TestCase):
    """The fallback model is the operator's: neither surface ships a default (RULES/07-A)."""

    def test_no_model_id_is_baked_into_the_fallback(self):
        src = (ROOT / "smidja" / "smidja_modules" / "agents.py").read_text(encoding="utf-8")
        seen = []
        for node in ast.walk(ast.parse(src)):
            if not isinstance(node, ast.Assign):
                continue
            names = [t.id for t in node.targets if isinstance(t, ast.Name)]
            if not any(n.startswith("FALLBACK_MODEL_") for n in names):
                continue
            call = node.value
            self.assertIsInstance(call, ast.Call, "a fallback model is read from env, not assigned")
            self.assertEqual(ast.unparse(call.func), "os.environ.get")
            self.assertEqual(len(call.args), 2, "every read carries its documented default")
            self.assertEqual(ast.literal_eval(call.args[1]), "",
                             f"{names[0]} ships no model id: the operator names the fallback")
            seen += names
        self.assertEqual(sorted(seen), ["FALLBACK_MODEL_OPENCODE", "FALLBACK_MODEL_PI"])

    def test_an_empty_fallback_disables_the_retry(self):
        sys.path.insert(0, str(ROOT / "smidja"))
        try:
            from smidja_modules import agents
        finally:
            sys.path.pop(0)
        saved = {k: os.environ.pop(k, None) for k in
                 ("SMIDJA_FALLBACK_MODEL_PI", "SMIDJA_FALLBACK_MODEL_OPENCODE")}
        try:
            # the constants are read at import; re-read them the way the module does
            self.assertEqual(os.environ.get("SMIDJA_FALLBACK_MODEL_PI", ""), "")
            agent = type("A", (), {"coding_agent": "pi", "model": "p/m"})()
            agents.FALLBACK_MODEL_PI = ""
            agents.FALLBACK_MODEL_OPENCODE = ""
            self.assertIsNone(agents._fallback_model(agent), "no fallback named, no retry")
            agents.FALLBACK_MODEL_PI = "p/fb"
            self.assertEqual(agents._fallback_model(agent), "p/fb")
            agent.model = "p/fb"
            self.assertIsNone(agents._fallback_model(agent), "already on the fallback, no second try")
        finally:
            for k, v in saved.items():
                if v is not None:
                    os.environ[k] = v


if __name__ == "__main__":
    unittest.main()