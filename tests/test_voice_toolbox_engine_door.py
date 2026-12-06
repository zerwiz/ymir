"""The toolbox's /engine door: who may press it, what a press is, and what a press does (2026-12-06).

Judge items 4 and 5 on pull request 1014. `/engine` hands the window the helm's own launch —
`voice-door.sh host --now` — and `--now` is exactly the flag that steps past the desk guard. That is
right for a press on the operator's own window and wrong for anything else that can reach the port,
so this suite proves the two refusals before it proves the work:

  * a page whose Origin is not this machine is refused **403**, and nothing is spawned;
  * a bare POST is refused **400** — the press must say `{"action": "start"}`.

and then `_engine_start()` in its four states: the engine already answering, a raise younger than
240 s, a raise that hung past 240 s (a press may replace it), and a spawn that fails.
"""
import importlib.util
import json
import os
import shutil
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock

TOOLBOX = Path(__file__).resolve().parents[1] / "bin" / "voice" / "voice-toolbox.py"

_MOD = None


def _load():
    """Import the toolbox once. Importing it starts nothing — its server is under __main__."""
    global _MOD
    if _MOD is None:
        spec = importlib.util.spec_from_file_location("voice_toolbox_engine_door", TOOLBOX)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _MOD = mod
    return _MOD


class _Run:
    """What subprocess.run hands back, with only the fields the door reads."""

    def __init__(self, stdout=""):
        self.stdout = stdout
        self.stderr = ""
        self.returncode = 0


def _proc(running_pids, ages):
    """A stand-in for subprocess.run that answers pgrep and ps, and nothing else."""

    def run(cmd, **kw):
        if cmd[:1] == ["pgrep"]:
            return _Run(" ".join(running_pids))
        if cmd[:1] == ["ps"]:
            pid = cmd[cmd.index("-p") + 1] if "-p" in cmd else ""
            return _Run(str(ages.get(pid, 0)))
        raise AssertionError("the door ran a command this test did not expect: %r" % (cmd,))

    return run


class EngineStart(unittest.TestCase):
    """_engine_start(): four states, and the launch it actually hands down."""

    def setUp(self):
        self.mod = _load()
        self.tmp = Path(tempfile.mkdtemp())
        self.home_was = self.mod.HOME
        self.mod.HOME = self.tmp
        self.repo_was = self.mod.REPO
        self.mod.REPO = self.tmp / "tree"
        (self.mod.REPO / "bin" / "voice").mkdir(parents=True)
        (self.mod.REPO / "bin" / "voice" / "voice-door.sh").write_text("#!/usr/bin/env bash\n")
        self.spawned = []

    def tearDown(self):
        self.mod.HOME = self.home_was
        self.mod.REPO = self.repo_was
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _popened(self, *a, **kw):
        self.spawned.append((a, kw))
        return mock.MagicMock()

    def test_an_engine_that_answers_is_not_raised_again(self):
        with mock.patch.object(self.mod, "_engine_answer", return_value=True), \
             mock.patch.object(self.mod.subprocess, "run", _proc(["111"], {"111": 5})), \
             mock.patch.object(self.mod.subprocess, "Popen", self._popened):
            out = self.mod._engine_start()
        self.assertTrue(out["ok"])
        self.assertIn("already answering", out["detail"])
        self.assertEqual(self.spawned, [])

    def test_a_raise_younger_than_240s_is_already_starting(self):
        with mock.patch.object(self.mod, "_engine_answer", return_value=False), \
             mock.patch.object(self.mod.subprocess, "run", _proc(["111"], {"111": 42})), \
             mock.patch.object(self.mod.subprocess, "Popen", self._popened):
            out = self.mod._engine_start()
        self.assertTrue(out["ok"])
        self.assertIn("already starting", out["detail"])
        self.assertEqual(self.spawned, [], "a raise in flight must not be duplicated")

    def test_a_raise_hung_past_240s_is_replaced(self):
        with mock.patch.object(self.mod, "_engine_answer", return_value=False), \
             mock.patch.object(self.mod.subprocess, "run", _proc(["111"], {"111": 300})), \
             mock.patch.object(self.mod.subprocess, "Popen", self._popened):
            out = self.mod._engine_start()
        self.assertTrue(out["ok"])
        self.assertEqual(out["detail"], "starting")
        self.assertEqual(len(self.spawned), 1, "a hung start must be replaceable by a press")
        argv, kw = self.spawned[0]
        self.assertEqual(argv[0], ["bash", str(self.mod._engine_root() / "bin" / "voice" / "voice-door.sh"),
                                   "host", "--now"])
        self.assertEqual(kw.get("cwd"), str(self.mod._engine_root()))
        self.assertTrue(kw.get("start_new_session"), "the engine must outlive the request")
        self.assertEqual(kw.get("stdin"), self.mod.subprocess.DEVNULL)

    def test_the_log_it_writes_to_is_the_home_state_voice_shelf(self):
        with mock.patch.object(self.mod, "_engine_answer", return_value=False), \
             mock.patch.object(self.mod.subprocess, "run", _proc([], {})), \
             mock.patch.object(self.mod.subprocess, "Popen", self._popened):
            self.mod._engine_start()
        self.assertEqual(len(self.spawned), 1)
        self.assertTrue((self.tmp / "state" / "voice" / "engine-raise.log").is_file(),
                        "the raise's own record must exist before the process is spawned")

    def test_a_spawn_that_fails_says_so_and_never_claims_a_start(self):
        def boom(*a, **kw):
            raise OSError("no such file or directory")

        with mock.patch.object(self.mod, "_engine_answer", return_value=False), \
             mock.patch.object(self.mod.subprocess, "run", _proc([], {})), \
             mock.patch.object(self.mod.subprocess, "Popen", boom):
            out = self.mod._engine_start()
        self.assertFalse(out["ok"])
        self.assertIn("could not be started", out["detail"])
        self.assertIn("no such file", out["detail"])


class OriginAndAction(unittest.TestCase):
    """The two refusals, proved over a real socket: 403 for a foreign page, 400 for a bare POST."""

    def setUp(self):
        self.mod = _load()
        self.tmp = Path(tempfile.mkdtemp())
        self.home_was = self.mod.HOME
        self.mod.HOME = self.tmp
        self.presses = []
        self.started = self.mod._engine_start
        self.mod._engine_start = lambda: (self.presses.append(1),
                                          {"ok": True, "detail": "starting"})[1]
        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), self.mod.Handler)
        self.port = self.srv.server_address[1]
        self.thread = threading.Thread(target=self.srv.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()
        self.thread.join(timeout=5)
        self.mod._engine_start = self.started
        self.mod.HOME = self.home_was
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _post(self, origin=None, payload=None, raw=None):
        body = raw if raw is not None else json.dumps(payload if payload is not None else {}).encode()
        req = urllib.request.Request("http://127.0.0.1:%d/engine" % self.port, data=body, method="POST")
        req.add_header("Content-Type", "application/json")
        if origin is not None:
            req.add_header("Origin", origin)
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, json.loads(r.read() or b"{}")
        except urllib.error.HTTPError as exc:
            return exc.code, json.loads(exc.read() or b"{}")

    def test_the_operator_s_own_window_may_press_it(self):
        for origin in (None, "http://127.0.0.1:8891", "http://localhost:8891", "http://[::1]:8891"):
            code, body = self._post(origin=origin, payload={"action": "start"})
            self.assertEqual(code, 200, "%r was refused: %s" % (origin, body))
            self.assertTrue(body.get("ok"))
        self.assertEqual(len(self.presses), 4, "the door must reach _engine_start for each press")

    def test_a_page_from_anywhere_else_is_refused_403_and_raises_nothing(self):
        for origin in ("https://example.invalid", "http://127.0.0.1.example.invalid",
                       "https://127.0.0.1.nip.io"):
            code, body = self._post(origin=origin, payload={"action": "start"})
            self.assertEqual(code, 403, "%r was not refused: %s" % (origin, body))
            self.assertFalse(body.get("ok"))
        self.assertEqual(self.presses, [], "a foreign page must never spawn a process")

    def test_a_bare_post_is_refused_400_and_raises_nothing(self):
        for payload in ({}, {"action": ""}, {"action": "stop"}, None):
            code, body = self._post(origin="http://127.0.0.1:8891", payload=payload)
            self.assertEqual(code, 400, "%r was not refused: %s" % (payload, body))
            self.assertIn("action", body.get("detail", ""))
        self.assertEqual(self.presses, [], "an ambiguous POST must never spawn a process")

    def test_an_unparseable_body_is_refused_rather_than_treated_as_a_press(self):
        code, body = self._post(origin="http://127.0.0.1:8891", raw=b"not json at all")
        self.assertEqual(code, 400, body)
        self.assertEqual(self.presses, [])

    def test_the_action_is_read_without_case_or_padding(self):
        code, body = self._post(origin="http://127.0.0.1:8891", payload={"action": "  START "})
        self.assertEqual(code, 200, body)
        self.assertEqual(self.presses, [1])


if __name__ == "__main__":
    unittest.main()
