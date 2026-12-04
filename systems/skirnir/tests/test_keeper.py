#!/usr/bin/env python3
"""The remade Skirnir's recorded turns (plan 390 §3.6, §6.4): each message with the action the keeper must take.

    python3 systems/skirnir/tests/test_keeper.py

The ordinary is never refused; the irreversible is held with buttons; a message that touches the never-say list is
held with its entry named; without the keeper's home nothing changes. Secret-shaped strings are built from pieces.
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
SERVICES = HERE.parent / "services"
TURNS = json.loads((HERE / "keeper_turns.json").read_text())
SECRET_PARTS = ("sk-", "AAAABBBB" + "CCCCDDDD1111")


def build_home(on: bool) -> str:
    home = tempfile.mkdtemp()
    os.makedirs(os.path.join(home, "hodd", "data"))
    with open(os.path.join(home, "hodd", "data", "fleet.json"), "w") as fh:
        json.dump({"hosts": {}}, fh)
    if on:
        subprocess.run(["bash", str(SERVICES / "keeper-init.sh")], check=True, capture_output=True,
                       env={**os.environ, "YMIR_HOME": home})
    return home


def run(home: str, *args: str) -> dict:
    env = {**os.environ, "YMIR_HOME": home}
    env.pop("SKIRNIR_KEEPER_HOME", None)
    done = subprocess.run([sys.executable, "-I", str(SERVICES / "keeper.py"), *args], capture_output=True, text=True, env=env)
    return json.loads(done.stdout)


class Keeper(unittest.TestCase):
    def setUp(self):
        self.home = build_home(True)

    def test_recorded_turns(self):
        for turn in TURNS:
            say = turn["say"].replace("{SECRET}", "".join(SECRET_PARTS))
            got = run(self.home, "handle", say)
            self.assertEqual(got["action"], turn["action"], turn["say"])
            self.assertFalse(got.get("refused", False), turn["say"])
            if turn["class"] != "other":
                self.assertEqual(got["class"], turn["class"], turn["say"])
            if "cites" in turn:
                self.assertIn(turn["cites"], got.get("answer") or got.get("text"), turn["say"])
            if turn["action"] == "held":
                self.assertTrue(got["buttons"], "a held request carries buttons: " + turn["say"])

    def test_a_draft_is_filed_and_nothing_leaves(self):
        got = run(self.home, "handle", "draft a reply to the supplier")
        self.assertTrue((Path(self.home) / "keepers/communication/drafts" / got["file"]).is_file())

    def test_the_home_is_the_switch(self):
        self.assertTrue(run(self.home, "active")["active"])
        off = build_home(False)
        self.assertFalse(run(off, "active")["active"])
        subprocess.run(["bash", str(SERVICES / "keeper-init.sh"), "--off"], check=True, capture_output=True,
                       env={**os.environ, "YMIR_HOME": self.home})
        self.assertFalse(run(self.home, "active")["active"])

    def test_a_stricter_level_is_honoured_and_a_looser_one_is_not_invented(self):
        auto = Path(self.home) / "keepers/communication/autonomy.yaml"
        auto.write_text("send: decision\nirreversible: free\n")
        self.assertEqual(run(self.home, "handle", "send me the link")["action"], "held")
        self.assertEqual(run(self.home, "handle", "pay the invoice")["action"], "held")

    def test_a_missing_never_say_list_holds_everything(self):
        os.remove(Path(self.home) / "keepers/communication/rules/never-say.yaml")
        self.assertEqual(run(self.home, "guard", "hello there")["verdict"], "hold")

    def test_guard_passes_the_ordinary_and_redacts_with_the_entry(self):
        self.assertEqual(run(self.home, "guard", "Your day: the review moved to 14:30.")["verdict"], "pass")
        got = run(self.home, "guard", "the key is " + "".join(SECRET_PARTS))
        self.assertIn(got["verdict"], ("redact", "hold"))
        self.assertEqual(got["hits"][0]["id"], "secret")

    def test_alerts_come_as_one_message_with_buttons(self):
        got = run(self.home, "alert", "--kind", "meeting-cancelled", "The 14:00 review is cancelled.")
        self.assertIn("cancelled", got["message"])
        self.assertGreaterEqual(len(got["buttons"]), 2)
        self.assertLessEqual(len(got["buttons"]), 6)

    def test_engine_refuses_nothing_ordinary_with_the_keeper_and_keeps_the_walls_without(self):
        def ask(home: str, text: str) -> dict:
            done = subprocess.run([sys.executable, str(SERVICES / "skirnir.py"), "--tier", "owner", "--channel", "telegram",
                                   "--sender", "owner", "--text", text, "--chat", "1", "--sender-id", "1"],
                                  capture_output=True, text=True, timeout=120,
                                  env={**os.environ, "YMIR_HOME": home, "SKIRNIR_MODEL": "none"})
            lines = [ln for ln in done.stdout.splitlines() if ln.startswith("{")]
            self.assertTrue(lines, done.stderr[-300:])
            return json.loads(lines[-1])
        on = ask(self.home, "move my meeting to Friday")
        self.assertEqual(on["intent"], "keeper-held")
        self.assertFalse(on["refused"])
        off = ask(build_home(False), "move my meeting to Friday")
        self.assertEqual(off["intent"], "action")

    def test_every_telegram_send_passes_the_outbound_guard(self):
        # Each sendMessage either sends keeper_out(...) or a `reply` that answer() already passed through
        # keeper_out; send_voice speaks only that reply. A new send with raw text fails here.
        import re
        src = (SERVICES / "telegram.py").read_text()
        self.assertIn("return keeper_out(", src)
        sends = re.findall(r'sendMessage",\s*chat_id=[^,]+,\s*text=([^,(]+(?:\()?)', src)
        self.assertGreaterEqual(len(sends), 5)
        for text in sends:
            self.assertIn(text.strip(), ("keeper_out(", "reply", "text"), text)
        # the bare `text` sends live in send_voice, whose only caller hands it the guarded reply
        self.assertEqual(re.findall(r"send_voice\(([^,]+),\s*([^,]+),", src.split("def send_voice", 1)[1]),
                         [('chat.get("id")', "reply")])


if __name__ == "__main__":
    unittest.main(verbosity=1)
