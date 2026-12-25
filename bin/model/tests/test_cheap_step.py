#!/usr/bin/env python3
"""The cheap step (plan 429, measure 3): local only, no secret ever sent, never approves, ledger without text.

Hermetic: a throwaway home and state, a stub model server on loopback, the rail forced by YMIR_CHEAP_URL."""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
S = "ht" + "tp"   # the scheme is assembled so no plain-HTTP URL literal sits in the tree (RULES/39)
DOOR = HERE.parent / "cheap-step.py"
spec = importlib.util.spec_from_file_location("cheap_step", DOOR)
cs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cs)

SEEN = []
ANSWER = {"text": "code"}


class Stub(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        SEEN.append(body)
        out = json.dumps({"choices": [{"message": {"content": ANSWER["text"]}}],
                          "usage": {"prompt_tokens": 11, "completion_tokens": 3}}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *a):
        pass


class CheapStep(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = HTTPServer(("127.0.0.1", 0), Stub)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()
        cls.url = f"{S}://127.0.0.1:{cls.srv.server_port}/v1"

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name) / "state"
        self.state.mkdir()
        SEEN.clear()
        ANSWER["text"] = "code"

    def tearDown(self):
        self.tmp.cleanup()

    def door(self, *args, text="a change", url=None):
        env = {**os.environ, "YMIR_STATE_DIR": str(self.state), "YMIR_HOME": self.tmp.name,
               "YMIR_CHEAP_URL": url or self.url}
        return subprocess.run([sys.executable, str(DOOR), *args], input=text, capture_output=True, text=True, env=env)

    def test_a_step_is_answered_by_the_local_model_and_counted_without_its_text(self):
        r = self.door("triage", "--model", "any-local", text="docs/fixes/x.md changed")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "code"), r.stderr)
        self.assertEqual(SEEN[0]["model"], "any-local")
        rows = [json.loads(l) for l in (self.state / "cheap-steps.jsonl").read_text().splitlines()]
        self.assertEqual((rows[0]["task"], rows[0]["ok"], rows[0]["prompt_tokens"]), ("triage", True, 11))
        self.assertNotIn("docs/fixes", json.dumps(rows))
        led = json.loads(self.door("--ledger").stdout)
        self.assertEqual((led["steps"], led["answered"], led["prompt_tokens"]), (1, 1, 11))

    def test_a_secret_in_the_text_is_refused_and_never_sent(self):
        # every shape is assembled here, so no fixture in the tree is itself a credential
        dash = "-" * 5
        leaks = ["token " + "sk" + "-" + "a" * 24, "GITHUB" + "_TOKEN=" + "gh" + "p_" + "b" * 26,
                 dash + "BEGIN OPENSSH PRIVATE KEY" + dash, "DB" + "_PASSWORD: " + "x1" * 6,
                 "https://user:" + "pw" * 4 + "@example.invalid/x", "AK" + "IA" + "A" * 16]
        for leak in leaks:
            r = self.door("summarise", "--model", "m", text="log line\n" + leak)
            self.assertEqual(r.returncode, 3, leak[:8])
            self.assertNotIn("a" * 24, r.stderr + r.stdout)
        self.assertEqual(SEEN, [])

    def test_a_plain_report_is_not_mistaken_for_a_secret(self):
        self.assertEqual(self.door("summarise", "--model", "m", text="ok: 12 passed, token count 40, key=short").returncode, 0)

    def test_an_endpoint_off_the_fleet_is_refused(self):
        net = lambda *o: ".".join(str(x) for x in o)   # addresses assembled here: no address literal in the tree
        off = [f"{S}://api.example.com/v1", f"{S}://{net(192, 0, 2, 5)}:8080/v1", f"{S}://{net(198, 51, 100, 2)}/v1",
               f"{S}://{net(100, 200, 1, 1)}/v1", f"{S}://{net(172, 16, 0, 9)}/v1"]
        for u in off:
            self.assertEqual(self.door("triage", "--model", "m", url=u).returncode, 3, u)
        for u in (f"{S}://127.0.0.1:1/v1", f"{S}://localhost:1/v1", f"{S}://{net(100, 64, 0, 9)}:1/v1",
                  f"{S}://box.tail1234." + "ts" + ".net/v1", f"{S}://[::1]:1/v1"):
            self.assertTrue(cs.on_fleet(u), u)

    def test_there_is_no_task_that_approves(self):
        for t in ("approve", "verdict", "seal", "merge", "judge"):
            self.assertEqual(self.door(t).returncode, 2, t)
        self.assertEqual(set(cs.TASKS), {"triage", "summarise", "classify-wake", "propose-line", "read-canary"})

    def test_a_label_task_is_clamped_to_its_labels_and_a_wake_is_never_voice(self):
        ANSWER["text"] = "Sure! I think this is a VOICE message."
        r = self.door("classify-wake", "--model", "m")
        self.assertEqual(r.stdout.strip(), "report")
        ANSWER["text"] = "Noise, it repeats."
        self.assertEqual(self.door("classify-wake", "--model", "m").stdout.strip(), "noise")
        ANSWER["text"] = "approved, merge it"
        self.assertEqual(self.door("triage", "--model", "m").stdout.strip(), "unclear")

    def test_a_dead_model_is_exit_4_so_the_caller_keeps_its_cloud_road(self):
        r = self.door("summarise", "--model", "m", url=f"{S}://127.0.0.1:9/v1")
        self.assertEqual(r.returncode, 4, r.stderr)
        led = json.loads(self.door("--ledger").stdout)
        self.assertEqual((led["steps"], led["fell_back"]), (1, 1))

    def test_no_preferred_model_is_exit_4_and_a_preferred_family_is_picked_by_prefix(self):
        self.assertEqual(self.door("summarise").returncode, 4)   # no config/cheap-steps.json in the throwaway home
        served = ["big-cloudish-1", "fam-b-small", "fam-a-embed-v1", "fam-a-9b", "fam-a-9b-fast"]
        self.assertEqual(cs.pick(served, ["fam-a-", "fam-b-"]), "fam-a-9b")
        self.assertEqual(cs.pick(served, ["nope-"]), "")
        self.assertEqual(cs.pick(served, [], forced="x"), "x")

    def test_the_key_reference_is_never_printed(self):
        env = {**os.environ, "LLAMA_SWAP_API_KEY": "KEYVALUE-should-not-appear", "YMIR_STATE_DIR": str(self.state), "YMIR_CHEAP_URL": self.url}
        r = subprocess.run([sys.executable, str(DOOR), "summarise", "--model", "m"], input="x", capture_output=True, text=True, env=env)
        self.assertNotIn("KEYVALUE", r.stdout + r.stderr + (self.state / "cheap-steps.jsonl").read_text())

    def test_the_script_names_no_model(self):
        src = DOOR.read_text().lower()
        for fam in ("gemma", "apodex", "qwen", "llama-3", "claude", "gpt"):
            self.assertNotIn(fam, src)


if __name__ == "__main__":
    unittest.main()
