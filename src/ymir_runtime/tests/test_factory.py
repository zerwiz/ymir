"""The factory road: which road a brief takes, and who says 'done'."""

from __future__ import annotations

import contextlib
import io
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from ymir_runtime import factory, harness, proc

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
            if "emit" in argv:
                return proc.Completed(argv, 1, "", "")
            if argv[-1] == "default":
                return proc.Completed(argv, 0, default + "\n", "")
            return proc.Completed(argv, 0 if argv[-1] in served else 1, "", "")
        return run

    def test_the_lane_is_the_house_classifier(self):
        # judge of #1028, fifth round: factory.is_local once restated its own hints and disagreed with harness
        for model in ["apodex/x", "lmstudio/x", "localai/x", "llama-swap/m", "ollama/m", "on/m", "nomodel", ""]:
            sel = harness.HarnessSelection.__new__(harness.HarnessSelection)
            object.__setattr__(sel, "model", model)
            self.assertEqual(factory.is_local(model), sel.is_local, model)
            self.assertEqual(factory.is_local(model), harness.model_is_local(model), model)
        for hint in harness.LOCAL_PROVIDER_HINTS:
            self.assertTrue(factory.is_local(f"{hint}/m"), hint)
        self.assertTrue(factory.is_local("apodex/x"))
        self.assertFalse(hasattr(factory, "_LOCAL"))

    def test_online_first_then_home_then_local(self):
        pick = lambda env, served: factory.pick_model(
            "", root=Path("/r"), env=env, runner=self.runner(served, "home/m"))[0]
        env = {"SMIDJA_ONLINE_MODEL": "on/m", "SMIDJA_LOCAL_MODEL": "llama-swap/m"}
        self.assertEqual(pick(env, {"on/m", "home/m", "llama-swap/m"}), "on/m")
        self.assertEqual(pick(env, {"home/m", "llama-swap/m"}), "home/m")
        self.assertEqual(pick(env, {"llama-swap/m"}), "llama-swap/m")
        with self.assertRaises(ValueError):
            pick(env, set())

    def test_the_local_rail_is_only_a_fallback_and_says_so(self):
        # even a home whose default is local does not jump the online lane
        env = {"SMIDJA_ONLINE_MODEL": "on/m"}
        run = self.runner({"on/m", "llama-swap/home"}, "llama-swap/home")
        self.assertEqual(factory.pick_model("", root=Path("/r"), env=env, runner=run)[0], "on/m")
        run = self.runner({"llama-swap/home"}, "llama-swap/home")
        model, source = factory.pick_model("", root=Path("/r"), env=env, runner=run)
        self.assertEqual(model, "llama-swap/home")
        self.assertIn("LOCAL FALLBACK", source)
        self.assertIn("on/m", source)

    def test_the_online_key_comes_from_the_vault(self):
        def run(argv, **_):
            # the door prints no value: it writes into the file named by --out
            Path(argv[argv.index("--out") + 1]).write_text("export ACME_API_KEY='k y'\n", encoding="utf-8")
            return proc.Completed(argv, 0, "", "")

        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            (home / "config").mkdir()
            (home / "config" / "vault-keys.yaml").write_text(
                "# the operator's own table\nacme: ACME_API_KEY\n", encoding="utf-8")
            env = {"YMIR_HOME": str(home)}
            got = factory.lane_env("acme/m", root=Path("/r"), env=env, runner=run)
            self.assertEqual(got.get("ACME_API_KEY"), "k y")
            self.assertEqual(set(got) - set(env), {"ACME_API_KEY"})
            # a provider the operator never named gets no key, whatever the vault holds
            self.assertEqual(factory.lane_env("llama-swap/m", root=Path("/r"), env=env, runner=run), env)
        with tempfile.TemporaryDirectory() as bare:
            # and with no table at all, nothing is invented for any provider
            self.assertEqual(factory.lane_env("acme/m", root=Path("/r"), env={"YMIR_HOME": bare}, runner=run),
                             {"YMIR_HOME": bare})

    def test_the_stamped_config_names_an_online_model(self):
        config = (Path(factory.__file__).resolve().parents[2] / factory.CONFIG).read_text(encoding="utf-8")
        models = [line.split("model:", 1)[1].split("#")[0].strip() for line in config.splitlines()
                  if line.strip().startswith("model: ")]
        self.assertTrue(models)
        for model in models:
            # RULES/07: no model or provider as a value in a tracked config — the online lane is named by env
            self.assertIn("${SMIDJA_ONLINE_MODEL", model)
            self.assertNotIn("/", model.replace("${SMIDJA_ONLINE_MODEL:-}", ""))
            self.assertNotIn("opencode-go", model)
            self.assertNotIn("deepseek", model)

    def test_the_vault_table_is_the_operator_file_and_the_only_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            env = {"YMIR_HOME": str(home)}
            # RULES/07-A: with no file there is no table — no provider this code invented
            self.assertEqual(factory.vault_keys(env), {})
            (home / "config").mkdir()
            (home / "config" / "vault-keys.yaml").write_text(
                "# the operator's own table\nacme:   ACME_KEY   # a hosted lane this house does not ship\n",
                encoding="utf-8")
            keys = factory.vault_keys(env)
            self.assertEqual(keys, {"acme": "ACME_KEY"}, "the file says what the table is, and nothing else does")

    def test_the_shipped_template_names_no_provider(self):
        example = (Path(factory.__file__).resolve().parents[2] / "config" / "vault-keys.yaml.example")
        self.assertTrue(example.is_file(), "the shape of the operator's table is documented in the repo")
        live = [line.split(":", 1)[0].strip() for line in example.read_text(encoding="utf-8").splitlines()
                if line.strip() and not line.lstrip().startswith("#")]
        self.assertEqual(live, [], "a template ships the shape, never a provider as a value (RULES/07-A)")

    def test_a_named_model_is_never_swapped(self):
        with self.assertRaises(ValueError):
            factory.pick_model("no/such", root=Path("/r"), env={}, runner=self.runner({"home/m"}, "home/m"))


class Judgement(unittest.TestCase):
    def judge(self, **kwargs):
        with tempfile.TemporaryDirectory() as tmp:
            return factory.verdict(trace(Path(tmp) / "s.db", **kwargs), "aaaa1111")

    def test_every_phase_green_is_success(self):
        self.assertTrue(self.judge().passed)

    def test_the_table_never_carries_a_login_name(self):
        result = self.judge(phases=[("request", "success")] + GREEN)
        self.assertIn("| request | engineer |", result.table())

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
            request = state / "request.md"
            request.write_text("Add a `--json` flag. More words.\n")
            spec = {"seat_id": "t", "smidja_id": "aaaa1111", "chain": "sdlc", "model": "p/m",
                    "worktree": tmp, "request": str(request), "db": str(db), "pr": False, "test_command": ""}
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
            self.page = factory.table_path(spec).read_text(encoding="utf-8")
        self.toasts = [a for a in calls if any(part.endswith("notify/send.sh") for part in a)]
        acclaim = next(a for a in calls if any("eindri-acclaim.sh" in part for part in a))
        return code, acclaim, started

    def test_a_clean_exit_over_a_failed_gate_is_reported_failed(self):
        code, acclaim, started = self.go(gates=[("review_1", "verdict_consistent", 0)])
        self.assertEqual(code, 1)
        self.assertEqual(acclaim[acclaim.index("--terminal") + 1], "failed")
        self.assertTrue(started)
        self.assertIn("Smiðja run failed", self.toasts[-1][-1])

    def test_every_toast_says_what_happened_and_only_opens_a_page(self):
        self.go()
        self.assertEqual(len(self.toasts), 2)
        self.assertEqual(self.toasts[0][-1], "Smiðja run started: Add a --json flag; click opens its phase table")
        self.assertIn("passed every phase", self.toasts[1][-1])
        for toast in self.toasts:
            target = toast[toast.index("--target") + 1]
            self.assertTrue(target.startswith("file:") and target.endswith("phase-table.md"))
            self.assertNotIn("--button", toast)
        self.assertIn("| phase |", self.page)

    def test_an_earned_run_is_reported_done_with_the_verdict_as_evidence(self):
        code, acclaim, _ = self.go()
        self.assertEqual(code, 0)
        self.assertEqual(acclaim[acclaim.index("--terminal") + 1], "done")
        self.assertIn("factory verdict aaaa1111", acclaim[acclaim.index("--evidence") + 1])


class VerdictDoor(unittest.TestCase):
    """The door's own output: one JSON object with --json, the same table without it."""

    def door(self, *args, **kwargs):
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as tmp:
            db = trace(Path(tmp) / "s.db", **kwargs)
            with contextlib.redirect_stdout(out):
                code = factory.main(["verdict", "aaaa1111", "--db", str(db), *args], env={})
        return code, out.getvalue()

    def test_json_is_one_object_with_the_four_keys_for_a_passing_run(self):
        code, out = self.door("--json")
        self.assertEqual(code, 0)
        payload = json.loads(out)
        self.assertEqual(out.strip().count("\n"), 0, "exactly one line")
        self.assertEqual(set(payload), {"smidja_id", "passed", "why", "phases"})
        self.assertEqual(payload["smidja_id"], "aaaa1111")
        self.assertIs(payload["passed"], True)
        self.assertEqual(payload["why"], [])
        self.assertEqual([p["name"] for p in payload["phases"]], [n for n, _ in GREEN])
        for phase in payload["phases"]:
            self.assertEqual(set(phase), {"seq", "name", "owner", "status", "gates"})

    def test_json_says_why_a_run_did_not_earn_success_and_exits_one(self):
        code, out = self.door("--json", gates=[("build", "diff_matches_claims", 0)])
        self.assertEqual(code, 1)
        payload = json.loads(out)
        self.assertIs(payload["passed"], False)
        self.assertIn("gate diff_matches_claims failed in phase build", payload["why"])

    def test_json_over_no_trace_still_speaks_json_and_exits_one(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = factory.main(["verdict", "aaaa1111", "--db", "/nonexistent/s.db", "--json"], env={})
        self.assertEqual(code, 1)
        payload = json.loads(out.getvalue())
        self.assertIs(payload["passed"], False)
        self.assertTrue(payload["why"])
        self.assertEqual(payload["phases"], [])

    def test_without_the_flag_the_table_and_the_line_are_unchanged(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = trace(Path(tmp) / "s.db")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = factory.main(["verdict", "aaaa1111", "--db", str(db)], env={})
            self.assertEqual(code, 0)
            self.assertEqual(out.getvalue(),
                             factory.verdict(db, "aaaa1111").table() + "\nverdict: success\n")
            self.assertNotIn("{", out.getvalue())

    def test_without_the_flag_a_failed_run_keeps_its_table_and_exits_one(self):
        code, out = self.door(gates=[("build", "diff_matches_claims", 0)])
        self.assertEqual(code, 1)
        self.assertTrue(out.startswith("| # | phase |"))
        self.assertEqual(out.splitlines()[-1],
                         "verdict: FAIL — gate diff_matches_claims failed in phase build")


if __name__ == "__main__":
    unittest.main()
