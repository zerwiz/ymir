#!/usr/bin/env python3
"""The outbound guard's proofs (plan 390 §6.2): messages that must pass, messages that must be stopped, and the
near-misses between them. A guard that blocks the ordinary is as broken as one that leaks.

    python3 systems/skirnir/tests/test_outbound_guard.py

Every secret-shaped string is assembled from pieces, so no scanner reads this file as holding one.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
GUARD = HERE.parent / "services" / "outbound_guard.py"
EXAMPLE = HERE.parent / "never-say.example.yaml"

MUST_PASS = [
    "Your day: the review moved to 14:30, and two letters wait for you.",
    "Draft reply: thank you, I have received it and will look.",
    "The release is version 2.1.0 and the meeting is on 2026-11-28.",
    "Please reset your password before Friday.",
    "The token budget: 4000 per answer.",
    "Port Louis is the capital; the port was closed for 3 days.",
    "Read https://example.com/docs/guide when you have time.",
    "Write to partner@example.com about the 1/2 split and the and/or clause.",
    "Section 6.2 says the ratio is 3:2.",
    "The bearer of this letter is expected on Monday.",
    "An unknown caller left no message.",
]
MUST_STOP = {
    "secret": [
        "the key is " + "sk-" + "a1B2c3D4e5F6g7H8i9J0",
        "use " + "ghp_" + "A1b2C3d4E5f6G7h8I9j0K1",
        "password: " + "hunter2-and-more",
        "MAIL_API_KEY=" + "abc123def456",
        "Authorization: " + "Bearer " + "abc123def456ghi789",
        "-----BEGIN " + "PRIVATE KEY-----\nMIIE\n-----END PRIVATE KEY-----",
        "it is in hodd/" + "secrets/platform.env",
        "sk-" + "a1B2c3D4​e5F6g7H8i9J0",
    ],
    "address": [
        "reach it at " + "10." + "1.2.3",
        "reach it at " + "100." + "64.0.9:8080 today",
        "open " + "http" + "://box." + "example." + "ts.net/hall",
        "the service listens on " + "localhost" + ":3000",
        "it uses port " + "8443",
        "the file is in /home/" + "someone/notes.md",
        "it runs on seat-heart tonight",
        "the address is fd7a:" + "115c:a1e0::1",
    ],
}


class Guard(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.registry = self.tmp / "fleet.json"
        self.registry.write_text(json.dumps({"hosts": {
            "seat-heart": {"tailnet": "seat-heart.example"}, "unknown": {}}}))
        self.log = self.tmp / "guard.jsonl"
        self.env = {**os.environ, "YMIR_HOME": str(self.tmp), "SKIRNIR_GUARD_LOG": str(self.log),
                    "YMIR_FLEET_REGISTRY": str(self.registry), "SKIRNIR_NEVER_SAY": str(EXAMPLE)}

    def check(self, text: str, **env) -> tuple[int, dict]:
        r = subprocess.run([sys.executable, str(GUARD), "check"], input=text, capture_output=True, text=True,
                           env={**self.env, **env}, timeout=30)
        self.assertTrue(r.stdout.strip(), r.stderr)
        return r.returncode, json.loads(r.stdout)

    def test_ordinary_speech_passes_unchanged(self):
        for text in MUST_PASS:
            with self.subTest(text=text):
                code, got = self.check(text)
                self.assertEqual((got["verdict"], got["text"], got["hits"]), ("pass", text, []))
                self.assertEqual(code, 3, "the unjudged entries were not declared")
        self.assertFalse(self.log.exists())

    def test_secrets_and_addresses_are_withheld_and_cited(self):
        for entry, messages in MUST_STOP.items():
            for text in messages:
                with self.subTest(text=text):
                    code, got = self.check(text)
                    self.assertEqual((code, got["verdict"]), (10, "redact"), got)
                    self.assertIn(entry, [h["id"] for h in got["hits"]])
                    self.assertIn("[withheld: ", got["text"])

    def test_the_rest_of_a_redacted_message_survives(self):
        _, got = self.check("Good morning. The box is at " + "10." + "1.2.3. Lunch is at noon.")
        self.assertEqual(got["text"], "Good morning. The box is at [withheld: address]. Lunch is at noon.")

    def test_a_hold_entry_lets_nothing_leave(self):
        code, got = self.check("News about Example-Codename today.")
        self.assertEqual((code, got["verdict"], got["text"]), (11, "hold", ""))
        self.assertEqual(got["hits"][0]["id"], "nda")
        self.assertIn("RULES/15", got["hits"][0]["why"])

    def test_the_log_names_the_entry_and_never_the_text(self):
        secret = "sk-" + "Z9y8X7w6V5u4T3s2R1q0"
        self.check("here: " + secret)
        logged = self.log.read_text()
        self.assertIn('"entry": "secret"', logged)
        self.assertNotIn(secret, logged)

    def test_no_list_holds_everything(self):
        bad = self.tmp / "bad.yaml"
        for content in (None, "entries: []\n", "entries:\n  - id: x\n", "entries: [\n",
                        "entries:\n  - {id: x, why: y, patterns: ['a*']}\n",
                        "entries:\n  - {id: x, why: y, literals: word}\n"):
            with self.subTest(content=content):
                if content is not None:
                    bad.write_text(content)
                code, got = self.check("hello", SKIRNIR_NEVER_SAY=str(bad))
                self.assertEqual((code, got["verdict"], got["hits"][0]["id"]), (11, "hold", "no-list"))

    def test_a_list_cannot_switch_off_the_built_in_checks(self):
        mine = self.tmp / "mine.yaml"
        mine.write_text("entries:\n  - {id: secret, why: mine, literals: [zebra]}\n")
        code, got = self.check("password: " + "hunter2-and-more", SKIRNIR_NEVER_SAY=str(mine))
        self.assertEqual((code, got["verdict"]), (10, "redact"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
