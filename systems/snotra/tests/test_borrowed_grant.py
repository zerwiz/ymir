#!/usr/bin/env python3
"""The borrowed grant's proofs — plan 393 P2: a letter leaves when the grant lives on another seat.

Two real homes (a hand with no grant, a heart with one), the shipping doors on both, a stand-in ssh that runs
the remote command in the heart's home, and the same local Gmail server the outbound gate's proofs use.
Nothing here talks to Google or to a network, and nothing mocks the gate.

    python3 systems/snotra/tests/test_borrowed_grant.py
"""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
import unittest
from email import policy
from email.parser import BytesParser
from pathlib import Path

# the outbound gate's proofs hold the shared throwaway home and the stand-in mail server
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "bin/time/snotra/tests"))  # allow-superseded-path: names the real tests/ directory that never moved
from test_outbound_gate import APPROVE, MAIL, ROOT, Case  # noqa: E402


@unittest.skipUnless(shutil.which("age-keygen"), "age is not installed: the throwaway vault cannot be made")
class Borrowed(Case):
    def setUp(self) -> None:
        super().setUp()  # self.home holds the grant: it is the heart
        self.heart_env = dict(self.env)
        self.heart_env["XDG_STATE_HOME"] = str(self.tmp / "heart-state")
        self.heart_env["BROKK_RUNES_FILE"] = str(self.tmp / "heart-runes.md")
        self.heart_env["YMIR_RUNTIME_DIR"] = str(ROOT)
        self.heart_env["HOME"] = str(self.tmp / "heart-user")
        Path(self.heart_env["HOME"]).mkdir()

        hand = self.tmp / "hand-home"
        (hand / "hodd/secrets").mkdir(parents=True)
        (hand / "hodd/data").mkdir(parents=True)
        self.registry = hand / "hodd/data/fleet.json"
        self.registry.write_text(json.dumps({"heart": "seat-heart", "hosts": {
            "seat-heart": {"roles": ["heart"], "user": "ada", "tailnet": "seat-heart.example"},
            "seat-phone": {"roles": ["hand"], "tailnet": "seat-phone.example"}}}))

        # the road: a stand-in ssh that runs the remote command line as the heart would
        heart_env_file = self.tmp / "heart-env.json"
        heart_env_file.write_text(json.dumps(self.heart_env))
        self.road_log = self.tmp / "road.log"
        self.road_down = self.tmp / "road-down"
        ssh = self.tmp / "fake-ssh"
        ssh.write_text(f"""#!/usr/bin/env python3
import json, os, sys
open({str(self.road_log)!r}, "a").write(" ".join(sys.argv[1:]) + "\\n")
if os.path.exists({str(self.road_down)!r}) or sys.argv[-2] != "ada@seat-heart.example":
    sys.exit(255)
os.execvpe("sh", ["sh", "-c", sys.argv[-1]], json.load(open({str(heart_env_file)!r})))
""")
        ssh.chmod(0o755)

        user = self.tmp / "hand-user"
        user.mkdir()
        self.env.update({
            "HOME": str(user),
            "YMIR_HOME": str(hand),
            "YMIR_FLEET_REGISTRY": str(self.registry),
            "YMIR_HOST": "seat-phone",
            "YMIR_ROAD_SSH": str(ssh),
            "YMIR_TAILSCALE_DIR": str(self.tmp / "no-tailscale"),
        })
        self.letter = self.tmp / "report.md"
        self.letter.write_text("The report: **all well**.\n", encoding="utf-8")
        self.attachment = self.tmp / "figures one.txt"
        self.attachment.write_text("1 2 3\n", encoding="utf-8")

    def make_draft(self) -> str:
        r = self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--subject", "The report; $(touch x)",
                            "--body", str(self.letter), "--attach", str(self.attachment))
        self.assertEqual(r.returncode, 0, r.stderr)
        fields = r.stdout.strip().splitlines()[-1].split("\t")
        self.assertEqual(fields[0], "draft", r.stdout)
        self.assertEqual(fields[-1], "grant · door · borrowed from seat-heart", "a borrow hid itself")
        return fields[1]

    def test_1_the_letter_is_drafted_on_the_lender_with_its_words_and_files(self):
        did = self.make_draft()
        message = BytesParser(policy=policy.default).parsebytes(self.api.drafts[did])
        self.assertEqual(message["Subject"], "The report; $(touch x)", "an argument was read by a shell")
        self.assertIn("all well", message.get_body(("plain",)).get_content())
        self.assertIsNotNone(message.get_body(("html",)), "the letter went out undressed")
        self.assertEqual([a.get_filename() for a in message.iter_attachments()], ["figures one.txt"])
        sent_over = self.road_log.read_text()
        self.assertNotIn("fake-refresh", sent_over, "a token travelled")
        self.assertNotIn("The report", sent_over, "the letter travelled on the command line")

    def test_2_no_word_on_the_hand_means_no_send(self):
        did = self.make_draft()
        r = self.run_script(MAIL, "send", did)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("NOT APPROVED", r.stderr)
        self.assertEqual(self.api.sends, [])

    def test_3_approved_on_the_hand_sends_once_and_says_it_borrowed(self):
        did = self.make_draft()
        self.assertEqual(self.approve(did).returncode, 0)
        first = self.run_script(MAIL, "send", did)
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(first.stdout.strip(), f"sent\tm-{did}\tgrant · door · borrowed from seat-heart")
        self.assertEqual(self.api.sends, [did])
        self.assertIn(f"SPENT mail {did}", self.ledger(), "the hand's record does not say it was sent")
        second = self.run_script(MAIL, "send", did)
        self.assertNotEqual(second.returncode, 0, "one word released the letter twice")
        self.assertEqual(self.api.sends, [did])

    def test_4_a_letter_edited_after_approval_is_refused(self):
        did = self.make_draft()
        self.assertEqual(self.approve(did).returncode, 0)
        self.api.drafts[did] = self.api.drafts[did].replace(b"all well", b"all lost")
        r = self.run_script(MAIL, "send", did)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("STALE", r.stderr)
        self.assertEqual(self.api.sends, [])

    def test_5_the_lender_checks_the_hash_itself(self):
        did = self.make_draft()
        r = subprocess.run(["bash", str(APPROVE), "approve-bytes", did, "0" * 64, "seat-phone"],
                           capture_output=True, text=True, env=self.heart_env, timeout=60)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("STALE", r.stderr)

    def test_6_status_declares_the_borrow(self):
        r = self.run_script(MAIL, "status")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), "gmail\tready\tgrant · door · borrowed from seat-heart")

    def test_7_no_road_is_one_line_naming_the_road_and_the_command(self):
        self.road_down.write_text("")
        r = self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--subject", "s", "--body", "hello")
        self.assertNotEqual(r.returncode, 0)
        lines = r.stderr.strip().splitlines()
        self.assertEqual(len(lines), 1, r.stderr)
        for words in ("seat-heart: no road", "bin/fleet/road-up.sh --role hand", "bin/mail/connect.sh google"):
            self.assertIn(words, lines[0])
        self.assertNotIn("credentials missing", r.stderr)
        self.assertEqual(self.api.drafts, {})

    def test_8_a_lender_never_borrows_in_turn(self):
        r = subprocess.run(["bash", str(MAIL), "status"], capture_output=True, text=True, timeout=60,
                           env={**self.env, "YMIR_MAIL_BORROW": "off"})
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no mailbox grant on this seat", r.stderr)

    def test_9_discard_goes_to_the_seat_that_holds_the_draft(self):
        did = self.make_draft()
        marker = Path(self.env["XDG_STATE_HOME"]) / "ymir/mail-borrowed" / did
        self.assertEqual(marker.read_text().strip(), "seat-heart")
        r = self.run_script(MAIL, "discard", did)
        # the stand-in server has no draft DELETE, so the lender reports the draft gone; either way it asked there
        self.assertIn("borrowed from seat-heart", r.stdout, r.stderr)
        self.assertFalse(marker.exists())


del Case  # the base class carries no proofs of its own

if __name__ == "__main__":
    unittest.main(verbosity=2)
