"""The fleet session scanner (plan 368) — synthetic logs only."""

from __future__ import annotations

import io
import json
import os
import re
import shutil
import subprocess
import tarfile
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from ymir_runtime.sessions import api, cli, collect, digest, reader, report, score, ship, shell, store
from ymir_runtime.sessions.common import NotSetUp, ScanError

NODE = shutil.which("node")


def pi_head(sid: str, cwd: str) -> list[dict]:
    return [
        {"type": "session", "version": 3, "id": sid, "timestamp": "2026-01-05T10:00:00.000Z", "cwd": cwd},
    ]


def pi_call(n: int, command: str, error: str = "") -> list[dict]:
    stamp = f"2026-01-05T10:{n:02d}:00.000Z"
    return [
        {"type": "message", "id": f"a{n}", "parentId": None, "timestamp": stamp,
         "message": {"role": "assistant", "model": "model-x", "provider": "p",
                     "content": [{"type": "toolCall", "id": f"c{n}", "name": "bash",
                                  "arguments": {"command": command}}]}},
        {"type": "message", "id": f"r{n}", "parentId": f"a{n}", "timestamp": stamp,
         "message": {"role": "toolResult", "toolCallId": f"c{n}", "toolName": "bash",
                     "content": [{"type": "text", "text": error or "ok"}], "isError": bool(error)}},
    ]


def lines(rows: list[dict]) -> str:
    return "".join(json.dumps(row) + "\n" for row in rows)


class Seat(unittest.TestCase):
    """A throwaway machine: its own HOME, state and vault."""

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ymir-scan."))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.home = self.tmp / "home"
        self.env = {
            "PATH": os.environ.get("PATH", ""),
            "HOME": str(self.home),
            "YMIR_HOME": str(self.tmp / "ymirhome"),
            "YMIR_STATE_DIR": str(self.tmp / "state"),
            "YMIR_VAULT_MNT": str(self.tmp / "vault"),
            "YMIR_SEAT": "seat-a",
        }
        self.pi_dir = self.home / ".pi" / "agent" / "sessions" / "--w--"
        self.pi_dir.mkdir(parents=True)

    def write_pi(self, rows: list[dict], name: str = "2026-01-05T10-00-00-000Z_s1.jsonl", mode: str = "w") -> Path:
        path = self.pi_dir / name
        with path.open(mode, encoding="utf-8") as handle:
            handle.write(lines(rows))
        return path

    def calls(self) -> list[dict]:
        return [r for r in report.load([collect.outbox(self.env)]) if r["kind"] == "call"]

    def raw_call_lines(self) -> int:
        text = collect.outbox(self.env).read_text(encoding="utf-8")
        return sum(1 for line in text.splitlines() if json.loads(line)["kind"] == "call")


@unittest.skipUnless(NODE, "node is not installed")
class CollectTest(Seat):
    def test_incremental_offset_never_counts_twice(self) -> None:
        path = self.write_pi(pi_head("s1", "/w/alpha") + pi_call(1, "ls") + pi_call(2, "false", "exit code 1"))
        first = collect.collect(self.env, since_days=None)
        self.assertEqual((first["files_read"], first["new_calls"]), (1, 2))

        again = collect.collect(self.env, since_days=None)
        self.assertEqual((again["files_read"], again["new_calls"]), (0, 0), "an unchanged file is not read")

        with path.open("a", encoding="utf-8") as handle:
            handle.write(lines(pi_call(3, "pwd")))
        third = collect.collect(self.env, since_days=None)
        self.assertEqual((third["files_read"], third["new_calls"]), (1, 1))
        self.assertEqual(self.raw_call_lines(), 3, "no call is written twice")

    def test_a_half_written_line_waits_for_the_next_run(self) -> None:
        path = self.write_pi(pi_head("s1", "/w/alpha") + pi_call(1, "ls"))
        tail = lines(pi_call(2, "pwd"))
        with path.open("a", encoding="utf-8") as handle:
            handle.write(tail[:-20])
        self.assertEqual(collect.collect(self.env, since_days=None)["new_calls"], 1)
        with path.open("a", encoding="utf-8") as handle:
            handle.write(tail[-20:])
        self.assertEqual(collect.collect(self.env, since_days=None)["new_calls"], 1)
        self.assertEqual(self.raw_call_lines(), 2)

    def test_only_executed_calls_count(self) -> None:
        said = {"type": "message", "id": "m1", "parentId": None, "timestamp": "2026-01-05T10:00:00.000Z",
                "message": {"role": "assistant", "model": "model-x", "content": [
                    {"type": "text", "text": "I could run guards.sh"},
                    {"type": "toolCall", "id": "never", "name": "bash", "arguments": {"command": "bash guards.sh"}}]}}
        self.write_pi(pi_head("s1", "/w/alpha") + [said] + pi_call(1, "grep -n x guards.sh"))
        collect.collect(self.env, since_days=None)
        self.assertEqual(len(self.calls()), 1, "a call with no result never ran")
        self.assertEqual(self.calls()[0]["scripts"], [], "naming a script is not running it")

    def test_failure_carries_kind_and_a_redacted_excerpt(self) -> None:
        secret = "ghp_" + "a" * 36
        self.write_pi(pi_head("s1", "/w/alpha") + pi_call(
            1, "bash tools/run.sh", f"cat: x: No such file or directory token={secret}"))
        collect.collect(self.env, since_days=None)
        call = self.calls()[0]
        self.assertEqual((call["is_error"], call["error_kind"], call["scripts"]), (True, "no_such_file", ["run.sh"]))
        self.assertNotIn(secret, collect.outbox(self.env).read_text(encoding="utf-8"))

    def test_a_worktree_session_joins_its_project_and_errand(self) -> None:
        self.write_pi(pi_head("s1", "/w/alpha/.yggdrasil/fix-it") + pi_call(1, "ls"))
        collect.collect(self.env, since_days=None)
        self.assertEqual((self.calls()[0]["project"], self.calls()[0]["errand"]), ("alpha", "fix-it"))

    def test_a_file_that_is_not_a_session_is_not_retried(self) -> None:
        journal = self.home / ".claude" / "projects" / "-w-alpha" / "journal.jsonl"
        journal.parent.mkdir(parents=True)
        journal.write_text(lines([{"type": "launched"}, {"type": "result"}]), encoding="utf-8")
        first = collect.collect(self.env, since_days=None)
        self.assertEqual((first["not_sessions"], first["unreadable"]), (1, 0))
        self.assertEqual(collect.collect(self.env, since_days=None)["files_read"], 0)

    def test_a_vault_session_never_leaves(self) -> None:
        self.write_pi(pi_head("s1", str(self.tmp / "vault" / "client")) + pi_call(1, "ls"))
        result = collect.collect(self.env, since_days=None)
        self.assertEqual((result["new_calls"], result["confidential"]), (0, 1))

    def test_current_codex_failures_and_commands_are_seen(self) -> None:
        """Codex now runs a script and answers in content blocks; session-scan 0.1.0 reads neither."""
        codex = self.home / ".codex" / "sessions" / "2026" / "01" / "05"
        codex.mkdir(parents=True)
        stamp = "2026-01-05T10:00:00.000Z"

        def run(call_id: str, code: str, head: str, body: str) -> list[dict]:
            return [
                {"timestamp": stamp, "type": "response_item",
                 "payload": {"type": "custom_tool_call", "call_id": call_id, "name": "exec", "input": code}},
                {"timestamp": stamp, "type": "response_item",
                 "payload": {"type": "custom_tool_call_output", "call_id": call_id, "output": [
                     {"type": "input_text", "text": head}, {"type": "input_text", "text": body}]}},
            ]

        shell_call = 'const r = await tools.exec_command({cmd: "bash a.sh", workdir: "/w"}); text(r)'
        (codex / "rollout-2026-01-05T10-00-00-x-2.jsonl").write_text(lines(
            [{"timestamp": stamp, "type": "session_meta", "payload": {"id": "x-2", "cwd": "/w/beta"}}]
            + run("k1", shell_call, "Script completed\nWall time 1s", '{"exit_code":0}')
            + run("k2", shell_call, "Script failed\nWall time 1s", "No such file or directory")
            + run("k3", shell_call, "Script completed\nWall time 1s", '{"exit_code":2,"output":"boom"}')
        ), encoding="utf-8")
        collect.collect(self.env, since_days=None)
        self.assertEqual([c["is_error"] for c in self.calls()], [False, True, True])
        self.assertEqual((self.calls()[0]["tool"], self.calls()[0]["scripts"]), ("bash", ["a.sh"]))

    def test_claude_and_codex_logs_are_read(self) -> None:
        claude = self.home / ".claude" / "projects" / "-w-alpha"
        claude.mkdir(parents=True)
        base = {"sessionId": "c-1", "cwd": "/w/alpha", "timestamp": "2026-01-05T10:00:00.000Z", "isSidechain": False}
        (claude / "c-1.jsonl").write_text(lines([
            {**base, "type": "assistant", "uuid": "u1", "parentUuid": None,
             "message": {"id": "msg1", "role": "assistant", "model": "model-c",
                         "content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": "./go.sh"}}]}},
            {**base, "type": "user", "uuid": "u2", "parentUuid": "u1",
             "message": {"role": "user", "content": [
                 {"type": "tool_result", "tool_use_id": "t1", "content": "command timed out", "is_error": True}]}},
        ]), encoding="utf-8")
        codex = self.home / ".codex" / "sessions" / "2026" / "01" / "05"
        codex.mkdir(parents=True)
        stamp = "2026-01-05T10:00:00.000Z"
        (codex / "rollout-2026-01-05T10-00-00-x-1.jsonl").write_text(lines([
            {"timestamp": stamp, "type": "session_meta", "payload": {"id": "x-1", "cwd": "/w/beta"}},
            {"timestamp": stamp, "type": "response_item",
             "payload": {"type": "function_call", "call_id": "k1", "name": "exec_command",
                         "arguments": json.dumps({"cmd": "python3 tool.py"})}},
            {"timestamp": stamp, "type": "response_item",
             "payload": {"type": "function_call_output", "call_id": "k1",
                         "output": "Process exited with code 2\n"}},
        ]), encoding="utf-8")
        collect.collect(self.env, since_days=None)
        got = {c["harness"]: (c["tool"], c["scripts"], c["is_error"], c["model"]) for c in self.calls()}
        self.assertEqual(got["claude"], ("bash", ["go.sh"], True, "model-c"))
        self.assertEqual(got["codex"][:3], ("bash", ["tool.py"], True))


class OldTarFile(tarfile.TarFile):
    """A Python before tarfile's filters: `extractall` does not know `filter=`."""

    def extractall(self, path=".", members=None, *, numeric_owner=False):
        super().extractall(path, members, numeric_owner=numeric_owner)


class ExtractTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ymir-scan."))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.dest = self.tmp / "dest"
        self.dest.mkdir()

    def tarball(self, name: str, kind: bytes = tarfile.REGTYPE) -> Path:
        path = self.tmp / "t.tgz"
        with tarfile.open(path, "w:gz") as archive:
            member = tarfile.TarInfo(name)
            member.type, member.linkname = kind, "../../outside"
            member.size = 2 if kind == tarfile.REGTYPE else 0
            archive.addfile(member, io.BytesIO(b"ok") if member.size else None)
        return path

    def extract_new(self, path: Path) -> None:
        with tarfile.open(path) as archive:
            reader.extract(archive, self.dest)

    def extract_old(self, path: Path) -> None:
        with OldTarFile.open(path) as archive, mock.patch.object(reader, "tarfile", SimpleNamespace()):
            reader.extract(archive, self.dest)

    @unittest.skipUnless(hasattr(tarfile, "data_filter"), "this Python has no tarfile filters")
    def test_with_the_filter_a_member_unpacks_and_a_traversal_is_refused(self) -> None:
        self.extract_new(self.tarball("package/a"))
        self.assertEqual((self.dest / "package" / "a").read_bytes(), b"ok")
        with self.assertRaises(tarfile.TarError):
            self.extract_new(self.tarball("../escape"))
        self.assertFalse((self.tmp / "escape").exists())

    def test_without_the_filter_a_member_unpacks(self) -> None:
        self.extract_old(self.tarball("package/a"))
        self.assertEqual((self.dest / "package" / "a").read_bytes(), b"ok")

    def test_without_the_filter_traversal_and_links_are_refused(self) -> None:
        for name, kind in (("../escape", tarfile.REGTYPE), ("package/../../escape", tarfile.REGTYPE),
                           (str(self.tmp / "escape"), tarfile.REGTYPE), ("package/link", tarfile.SYMTYPE),
                           ("package/hard", tarfile.LNKTYPE)):
            with self.subTest(name=name), self.assertRaises(ScanError):
                self.extract_old(self.tarball(name, kind))
        self.assertFalse((self.tmp / "escape").exists())
        self.assertEqual(list(self.dest.iterdir()), [])


class ShellTest(unittest.TestCase):
    def test_executed_scripts(self) -> None:
        for command, want in [
            ("bash bin/gates/guards.sh --all", ["guards.sh"]),
            ("./registers.sh", ["registers.sh"]),
            ('cd /x && timeout 60 bash "$ROOT/bin/inventory.sh" | tail -3', ["inventory.sh"]),
            ("FOO=1 python3 -I tools/a.py; node b.mjs", ["a.py", "b.mjs"]),
            ("bash -c 'bash inner.sh'", ["inner.sh"]),
            ("cat a.sh; grep x b.sh; ls *.py; bash -n c.sh; chmod +x d.sh", []),
            ("python3 -c 'print(1)' e.py", []),
            ("cat > f.sh <<'EOF'\nbash not-run.sh\nEOF\necho done", []),
            ("echo 'unterminated", []),
        ]:
            with self.subTest(command=command):
                self.assertEqual(shell.executed_scripts(command), want)


def call(seat: str, n: int, tool: str = "bash", error: str = "", **extra) -> dict:
    return {"kind": "call", "seat": seat, "sid": f"{seat}-s", "event_id": f"e{n}", "ts": "2026-01-05T10:00:00Z",
            "harness": "pi", "project": "alpha", "errand": "", "tool": tool, "scripts": [], "model": "model-x",
            "is_error": bool(error), "exit_code": None, "error_kind": error, "excerpt": error, **extra}


class ReportTest(unittest.TestCase):
    def test_rates_by_seat_tool_and_script_without_double_counting(self) -> None:
        rows = [call("seat-a", 1, scripts=["x.sh"]), call("seat-a", 2, error="timeout", scripts=["x.sh"]),
                call("seat-b", 1, tool="edit"), call("seat-a", 1, scripts=["x.sh"])]
        out = report.build(rows)
        self.assertEqual((out["total"]["calls"], out["total"]["failed"]), (3, 1))
        self.assertEqual(out["by_seat"][0], {"seat": "seat-a", "calls": 2, "failed": 1, "rate": 50.0})
        self.assertEqual(out["by_script"], [{"script": "x.sh", "calls": 2, "failed": 1, "rate": 50.0}])
        self.assertEqual(out["error_kinds"], [{"error_kind": "timeout", "failed": 1}])

    def test_public_view_names_no_machine_and_no_private_project(self) -> None:
        rows = [call("realbox", 1, project="secretclient", tool="mcp__secretthing", scripts=["private.sh"])]
        text = json.dumps(report.build(report.publish(rows, roles={"realbox": "forge"}, own_scripts=set())))
        for private in ("realbox", "secretclient", "secretthing", "private.sh"):
            self.assertNotIn(private, text)
        self.assertIn("seat-1 (forge)", text)


def pg_bin() -> Path | None:
    found = shutil.which("initdb")
    if found:
        return Path(found).parent
    options = sorted(Path("/usr/lib/postgresql").glob("*/bin/initdb"))
    return options[-1].parent if options else None


class LiteralTest(unittest.TestCase):
    """The jsonb literal is json no value can break, and no NUL ever reaches Postgres (2026-12-10)."""

    def body(self, rows: list[dict]) -> list[dict]:
        text = store.Store.literal(rows)
        found = re.match(r"^(\$y[0-9a-f]{16}\$)(.*)\1::jsonb$", text, re.S)
        self.assertIsNotNone(found, "the literal is one dollar-quoted jsonb value")
        return json.loads(found.group(2))

    def test_a_literal_escape_in_an_excerpt_is_kept_and_a_nul_is_dropped(self) -> None:
        # `\\u0000` (the six characters an excerpt may quote) and `\x00` (the character itself) are
        # different things: stripping the escape from the serialised json ate the first one.
        excerpt = "log: \\u0000 here, and a NUL \x00 there"
        self.assertEqual(self.body([call("seat-a", 1, error="timeout", excerpt=excerpt)])
                         [0]["excerpt"], "log: \\u0000 here, and a NUL  there")

    def test_a_nul_in_a_nested_script_name_is_dropped_too(self) -> None:
        self.assertEqual(self.body([call("seat-a", 1, scripts=["x\x00.sh"])])[0]["scripts"], ["x.sh"])


@unittest.skipUnless(os.environ.get("YMIR_TEST_PG_URL") or pg_bin(), "no Postgres to test against")
class StoreTest(unittest.TestCase):
    """The real SQL against a real, throwaway Postgres."""

    @classmethod
    def setUpClass(cls) -> None:
        url = os.environ.get("YMIR_TEST_PG_URL")
        if not url:
            tmp = Path(tempfile.mkdtemp(prefix="ymir-pg."))
            cls.addClassCleanup(shutil.rmtree, tmp, True)
            binary = pg_bin()
            subprocess.run([binary / "initdb", "-D", tmp / "d", "-U", "t", "-A", "trust"], check=True,
                           capture_output=True)
            subprocess.run([binary / "pg_ctl", "-D", tmp / "d", "-l", tmp / "log", "-w", "start",
                            "-o", f"-k {tmp} -c listen_addresses=''"], check=True, capture_output=True)
            cls.addClassCleanup(subprocess.run, [binary / "pg_ctl", "-D", tmp / "d", "-m", "immediate", "stop"],
                                capture_output=True)
            url = f"postgresql://t@/postgres?host={tmp}"
        cls.env = {"PATH": os.environ["PATH"], "YMIR_SESSIONS_PG_URL": url,
                   "YMIR_BREAKER_DIR": tempfile.mkdtemp(prefix="breaker-")}

    def setUp(self) -> None:
        self.db = store.Store(self.env)
        self.db.run("DROP SCHEMA IF EXISTS agent_sessions CASCADE;")

    def rows(self) -> list[dict]:
        session = {"kind": "session", "seat": "seat-a", "sid": "seat-a-s", "harness": "pi", "project": "alpha",
                   "errand": "", "model": "model-x", "started": "2026-01-05T10:00:00Z", "last": "2026-01-05T10:00:00Z"}
        return [session, call("seat-a", 1, scripts=["x.sh"]),
                call("seat-a", 2, error="timeout", excerpt="it's $ymir$ \\ \"quoted\" :'x'")]

    def counts(self) -> list[dict]:
        return self.db.query("SELECT (SELECT count(*) FROM agent_sessions.session) s, "
                             "(SELECT count(*) FROM agent_sessions.event) e, "
                             "(SELECT count(*) FROM agent_sessions.failure) f")

    def test_migration_and_ingest_are_idempotent(self) -> None:
        self.db.migrate()
        self.db.migrate()
        self.db.ingest(self.rows())
        self.db.ingest(self.rows() + self.rows())
        self.db.migrate()
        self.assertEqual(self.counts(), [{"s": 1, "e": 2, "f": 1}])

    def test_an_excerpt_with_a_literal_escape_ingests_and_reads_back(self) -> None:
        """One excerpt holding `\\u0000` as text must not make Postgres refuse the whole batch."""
        self.db.ingest([call("seat-a", 7, error="timeout", excerpt="log: \\u0000 and a NUL \x00 here")])
        rows = self.db.query("SELECT excerpt FROM agent_sessions.failure WHERE event_id = 'e7'")
        self.assertEqual(rows, [{"excerpt": "log: \\u0000 and a NUL  here"}])
        self.assertEqual(self.counts(), [{"s": 0, "e": 1, "f": 1}])

    def test_score_digest_and_api_read_the_store(self) -> None:
        self.db.ingest(self.rows())
        verdict = {"cause_class": "timeout", "risk": 1.5}
        done = score.score(self.db, scorer=lambda items: [{**verdict, "key": i["key"]} for i in items])
        self.assertEqual(done["scored"], 1)
        self.assertEqual(score.score(self.db, scorer=lambda items: self.fail("scored twice"))["scored"], 0)

        calls: list[tuple[str, dict]] = []

        def tool(door: str, name: str, args: dict) -> str:
            calls.append((name, args))
            return {"tickets_create": "ticket ymir/7 created (#41)", "namespaces_list": "ymir",
                    "tickets_list": "(no tickets)"}.get(name, "ok")

        digest.digest(self.db, tool=tool, days=36500, minimum=1)
        digest.digest(self.db, tool=tool, days=36500, minimum=1)
        self.assertEqual([n for n, _ in calls].count("tickets_create"), 1, "one ticket per class, ever")
        self.assertEqual([n for n, _ in calls].count("comments_post"), 0, "nothing twice on one day")
        self.db.run("UPDATE agent_sessions.class_ticket SET noted = current_date - 1;")
        self.assertEqual(digest.digest(self.db, tool=tool, days=36500, minimum=1)["updated"],
                         [{"cause_class": "timeout", "ticket_id": "41"}])
        digest.digest(self.db, tool=tool, days=36500, minimum=1)
        self.assertEqual([a["id"] for n, a in calls if n == "comments_post"], [41], "one comment a day")
        self.assertEqual([n for n, _ in calls].count("tickets_create"), 1)
        self.assertEqual([n for n, _ in calls].count("remember"), 1)

        summary = api.route(self.db, "/sessions/summary", {"days": "3650"})
        self.assertEqual((summary["calls"], summary["failed"]), (2, 1))
        self.assertEqual(api.route(self.db, "/sessions/failures", {"by": "tool", "days": "3650"})["rows"][0]["tool"], "bash")
        classes = api.route(self.db, "/sessions/classes", {"days": "3650"})["classes"]
        self.assertEqual((classes[0]["cause_class"], classes[0]["ticket_id"]), ("timeout", "41"))
        self.assertEqual(len(api.route(self.db, "/sessions/seat-a-s/timeline", {})["events"]), 2)
        self.assertEqual(len(api.route(self.db, "/sessions/lessons", {})["lessons"]), 1)
        hostile = api.route(self.db, "/sessions/x';DROP TABLE agent_sessions.event;--/timeline", {})
        self.assertEqual(hostile["events"], [])
        self.assertEqual(self.counts()[0]["e"], 2)


    def test_a_silent_julia_still_files_the_tickets_and_the_nightly_succeeds(self) -> None:
        self.db.ingest([call("seat-a", n, error="timeout") for n in range(6)]
                       + [call("seat-a", 9, error="unclassified")])
        made: list[dict] = []

        def tool(url: str, name: str, args: dict) -> str:
            made.extend([args] if name in ("tickets_create", "remember") else [])
            return {"tickets_create": "ticket ymir/8 created (#42)", "namespaces_list": "ymir"}.get(name, "")

        def silent(env):
            def run(items):
                raise ScanError("julia did not answer: fetch failed")
            return run

        out = io.StringIO()
        with mock.patch.object(score, "jev_scorer", silent), mock.patch.object(digest.mcp, "call", tool), \
                mock.patch.object(digest.mcp, "door", lambda name, env: name), \
                mock.patch.object(cli, "environment", lambda env: dict(self.env)), \
                mock.patch("sys.stdout", out), mock.patch("sys.stderr", io.StringIO()):
            self.assertEqual(cli.main(["nightly", "--days", "36500"]), 0)
        self.assertIn("filed unscored", out.getvalue())
        self.assertEqual([a["title"] for a in made], ["[sessions:unscored:timeout] agent tool calls keep failing: "
                                                      "unscored:timeout"])
        self.assertIn("unscored: julia did not answer", made[0]["description"])


class RoadTest(Seat):
    """The vault is the same on every seat, and the database address in it is the heart's loopback."""

    def road(self, extra: dict, hoard: str):
        env = {**self.env, **extra}
        with mock.patch.object(ship, "secret", lambda e, name: e.get(name) or hoard), \
                mock.patch.object(ship, "fleet", lambda e: {"heart": "the-heart", "hosts": {
                    "the-heart": {"user": "u", "tailnet": "heart.test"}}}), \
                mock.patch.object(ship, "Store") as database:
            return ship.road(env), database.called

    def test_a_seat_sends_over_ssh_and_the_heart_writes_directly(self) -> None:
        url = "postgresql://u@127.0.0.1:1/d"
        self.assertFalse(self.road({}, url)[1], "another seat never writes to the hoard's loopback address")
        self.assertTrue(self.road({"YMIR_SEAT": "the-heart"}, url)[1])
        self.assertTrue(self.road({"YMIR_SESSIONS_PG_URL": url}, "")[1])

    def test_a_heart_with_no_database_is_not_set_up_rather_than_broken(self) -> None:
        with mock.patch.object(ship, "secret", lambda e, n: ""), \
                mock.patch.object(ship, "fleet", lambda e: {"heart": "the-heart"}), \
                self.assertRaises(NotSetUp):
            ship.road({"YMIR_SEAT": "the-heart"})
        with mock.patch.object(cli, "run", side_effect=NotSetUp("no database")):
            self.assertEqual(cli.main(["sync"]), 78)


class FakeStore:
    def query(self, sql: str, variables: dict | None = None) -> list[dict]:
        return []


class ApiTest(unittest.TestCase):
    def test_the_default_port_is_a_random_five_digit_port(self) -> None:
        # RULES/07 C: never a well-known or four-digit default; a random number in 10000-32767.
        self.assertGreaterEqual(api.DEFAULT_PORT, 10000)
        self.assertLessEqual(api.DEFAULT_PORT, 32767)

    def test_refuses_any_bind_but_loopback(self) -> None:
        with self.assertRaises(ValueError):
            api.server(FakeStore(), "0.0.0.0", 0)

    def test_serves_json_and_refuses_writes(self) -> None:
        httpd = api.server(FakeStore(), "127.0.0.1", 0)
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        self.addCleanup(httpd.server_close)
        self.addCleanup(httpd.shutdown)
        base = f"http://127.0.0.1:{httpd.server_address[1]}"
        with urllib.request.urlopen(base + "/sessions/lessons") as response:
            self.assertEqual(json.load(response), {"lessons": []})
        for path, data, want in [("/sessions/lessons", b"x", 405), ("/nope", None, 404),
                                 ("/sessions/failures?by=excerpt", None, 400)]:
            with self.assertRaises(urllib.error.HTTPError) as caught:
                urllib.request.urlopen(base + path, data=data)
            self.assertEqual(caught.exception.code, want)
            caught.exception.close()


class ScorerDoorTest(unittest.TestCase):
    """A machine with no rail of its own names another's in the hoard (the heart's nightly)."""

    def test_the_door_and_the_rail_key_come_from_the_hoard(self) -> None:
        hoard = {"JEV_LOCAL_URL": "http://rail.test/v1/systemone", "LLAMA_SWAP_API_KEY": "rail-key"}
        seen: dict = {}

        def run(command, **kwargs):
            seen.update(kwargs["env"])
            return SimpleNamespace(returncode=1, stdout="",
                                   stderr='x.ts:3\n  throw new Error(`HTTP`);\nError: local HTTP 401.\n  at x\n')

        with mock.patch.object(score, "secret", lambda env, name: env.get(name) or hoard.get(name, "")), \
                mock.patch.object(score, "typescript_runtime", lambda env: "node"), \
                mock.patch.object(score.subprocess, "run", run), \
                self.assertRaises(ScanError) as caught:
            score.jev_scorer({})([{"key": "k"}])
        self.assertEqual((seen["JEV_LOCAL_URL"], seen["JEV_LOCAL_API_KEY"]),
                         ("http://rail.test/v1/systemone", "rail-key"))
        self.assertIn("julia did not answer: Error: local HTTP 401.", str(caught.exception))


@unittest.skipUnless(NODE, "node is not installed")
class ScoreWireTest(unittest.TestCase):
    def test_the_jev_client_scores_a_failure(self) -> None:
        items = [{"key": str(uuid.uuid4()), "tool": "bash", "error_kind": "timeout", "excerpt": "timed out"}]
        env = {**os.environ, "JEV_BACKEND": "mock"}
        verdicts = score.jev_scorer(env)(items)
        self.assertEqual(verdicts[0]["key"], items[0]["key"])
        self.assertIn(verdicts[0]["cause_class"], score.CAUSES)
        self.assertTrue(0 <= verdicts[0]["risk"] <= len(score.RISKS) - 1)


if __name__ == "__main__":
    unittest.main()
