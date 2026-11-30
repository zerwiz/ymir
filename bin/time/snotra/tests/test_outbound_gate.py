#!/usr/bin/env python3
"""The outbound gate's proofs — plan 124 §7, his word 2026-10-24:

    "the plans are now capable of sending out emails first to me so I can validate
     what's ever going out or made in the correct way."

Four behaviours, one per hole the audit measured:

  MailGate      an unapproved draft is refused AND the refusal is recorded;
                an approved draft sends exactly once; a second send is refused;
                a draft edited after approval is refused as STALE.
  CalendarGate  an invite with attendees defaults to no mail, and only an approved
                one sets sendUpdates=all; an edited event after approval is STALE;
                a cancel mails nobody unless it is approved too.
  GnaOwed       Gná's own ward still holds: nothing in bin/mail can send, and the send
                path she is owed stays owed to plan 116.

The Gmail and Calendar APIs are stood in for by a local HTTP server and the endpoints are
configuration (Rule 07: YMIR_GMAIL_API_BASE · YMIR_CALENDAR_API_BASE · YMIR_OAUTH_TOKEN_URL).
Nothing here talks to Google, and nothing here mocks the gate: the doors, the approval
records, the hash binding and the spending are the shipping ones.

    python3 bin/time/snotra/tests/test_outbound_gate.py            # every proof  # allow-superseded-path: this line records where the door WAS, or names the real tests/ directory that never moved
    python3 bin/time/snotra/tests/test_outbound_gate.py MailGate   # one hole  # allow-superseded-path: this line records where the door WAS, or names the real tests/ directory that never moved
"""

from __future__ import annotations

import base64
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
# The doors under test are the real ones. Until 2026-11-25 these three names pointed at the shims
# under bin/time/snotra/, which ca6faff37 retired on 2026-11-17; from then on 12 of the 16 proofs  # allow-superseded-path: history, names where the retired shims lived
# ran `bash <missing file>` and failed with exit 127 instead of judging the gate.
MAIL = ROOT / "systems/snotra/services/letters/mail-send.sh"
# The proofs that judge the door's own text read the same file (plan 231).
MAIL_REAL = MAIL
CAL = ROOT / "systems/snotra/services/calendar/calendar-invite.sh"
CAL_REAL = CAL
APPROVE = ROOT / "systems/snotra/services/approve/snotra-approve.sh"

# Since plan 322, `send` refuses a draft whose bytes carry no X-Ymir-Letter line. The door
# stamps it when it drafts; these stand-in drafts are put in the API by hand, so they carry the
# stamp the door would have written for a deliberate plain letter.
LETTER_MARK = "X-Ymir-Letter: undressed · a test note needs no typeface (plan 322)\r\n".encode()

# ── the two APIs, stood in for ───────────────────────────────────────────────────────


class Api:
    """What the server saw, and the drafts it holds. One instance per test."""

    def __init__(self) -> None:
        self.drafts: dict[str, bytes] = {}
        self.draft_threads: dict[str, str] = {}
        # a message that already sits in a thread, for --reply-to
        self.messages: dict[str, dict] = {
            "m-orig": {"threadId": "t-1", "headers": {"Message-ID": "<orig@example.test>",
                                                      "References": "<first@example.test>",
                                                      "Subject": "The plan for the quarter"}},
        }
        self.lengths: dict[str, int] = {}
        self.sends: list[str] = []
        self.events: list[dict] = []
        self.cancels: list[dict] = []
        self.tokens = 0
        # a second mailbox of its own (plan 397), reached only with its own grant
        self.second: "Api | None" = None
        # the mailbox's send-as list (plan 397): its own address, an accepted alias, one still pending
        self.send_as: list[dict] = [
            {"sendAsEmail": "operator@example.com", "displayName": "The Operator", "isPrimary": True},
            {"sendAsEmail": "operator@second.example", "displayName": "The Operator", "verificationStatus": "accepted"},
            {"sendAsEmail": "pending@third.example", "verificationStatus": "pending"},
        ]


def make_server(api: Api) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):  # the tests are the record, not the access log
            pass

        def _body(self) -> bytes:
            n = int(self.headers.get("Content-Length") or 0)
            return self.rfile.read(n) if n else b""

        def _json(self, code: int, doc) -> None:
            raw = json.dumps(doc).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _empty(self, code: int) -> None:
            self.send_response(code)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def _box(self) -> Api:
            """The mailbox the bearer token opens: each grant sees only its own drafts."""
            if api.second and self.headers.get("Authorization") == "Bearer second-token":
                return api.second
            return api

        def do_POST(self):
            u = urlparse(self.path)
            body = self._body()
            if u.path == "/token":
                api.tokens += 1
                form = parse_qs(body.decode())
                if form.get("refresh_token") == ["second-refresh"]:
                    if form.get("client_id") != ["second-client"] or form.get("client_secret") != ["second-secret"]:
                        return self._json(401, {"error": "unauthorized_client"})
                    return self._json(200, {"access_token": "second-token", "expires_in": 3600})
                return self._json(200, {"access_token": "fake-token", "expires_in": 3600})
            box = self._box()
            if u.path == "/gmail/v1/users/me/drafts/send":
                box.sends.append(json.loads(body or b"{}").get("id", ""))
                return self._json(200, {"id": "m-" + box.sends[-1]})
            if u.path == "/gmail/v1/users/me/drafts":
                payload = json.loads(body or b"{}")
                raw = (payload.get("message") or {}).get("raw") or ""
                did = f"{'s' if box is api.second else 'r'}-auto-{len(box.drafts) + 1}"
                box.drafts[did] = base64.urlsafe_b64decode(raw) if raw else b""
                box.draft_threads[did] = (payload.get("message") or {}).get("threadId") or ""
                return self._json(200, {"id": did, "message": {"id": "m-" + did}})
            if u.path == "/calendar/v3/calendars/primary/events":
                q = parse_qs(u.query)
                api.events.append({"body": json.loads(body or b"{}"),
                                   "sendUpdates": (q.get("sendUpdates") or ["<absent>"])[0]})
                return self._json(200, {"id": "e-1", "htmlLink": "http://example.invalid/e-1",
                                        "hangoutLink": "http://example.invalid/meet"})
            return self._empty(404)

        def do_GET(self):
            u = urlparse(self.path)
            box = self._box()
            m = re.match(r"^/gmail/v1/users/me/drafts/([^/]+)$", u.path)
            if m:
                did = unquote(m.group(1))
                if did not in box.drafts:
                    return self._json(404, {"error": {"message": "draft not found"}})
                raw = base64.urlsafe_b64encode(box.drafts[did]).decode()
                return self._json(200, {"id": did, "message": {"raw": raw}})
            mm = re.match(r"^/gmail/v1/users/me/messages/([^/]+)$", u.path)
            if mm:
                msg = box.messages.get(unquote(mm.group(1)))
                if not msg:
                    return self._json(404, {"error": {"message": "message not found"}})
                return self._json(200, {"id": mm.group(1), "threadId": msg["threadId"],
                                        "payload": {"headers": [{"name": k, "value": v} for k, v in msg["headers"].items()]}})
            if u.path == "/gmail/v1/users/me/settings/sendAs":
                return self._json(200, {"sendAs": box.send_as})
            if u.path == "/gmail/v1/users/me/profile":
                return self._json(200, {"emailAddress": "operator@example.com"})
            return self._empty(404)

        def do_DELETE(self):
            u = urlparse(self.path)
            d = re.match(r"^/gmail/v1/users/me/drafts/([^/]+)$", u.path)
            if d:
                return self._empty(204 if self._box().drafts.pop(unquote(d.group(1)), None) is not None else 404)
            m = re.match(r"^/calendar/v3/calendars/primary/events/([^/]+)$", u.path)
            if m:
                q = parse_qs(u.query)
                api.cancels.append({"id": unquote(m.group(1)),
                                    "sendUpdates": (q.get("sendUpdates") or ["<absent>"])[0]})
                return self._empty(204)
            return self._empty(404)

    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


# ── a DNS responder, so a recipient's MX comes from the test, not the internet ────────


class MxDns:
    """Answers every MX question with one record pointing back at the name.

    The mail door refuses a recipient whose domain publishes no mail exchanger (that ward is the reason a
    letter to a dead domain is not thrown away slowly). A test must not depend on the internet to satisfy it,
    and a test address must not be somebody's real mailbox — so the door is pointed at this, and the
    recipient lives in `.test`, which RFC 2606 reserves for exactly this.
    """

    def __init__(self) -> None:
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.settimeout(0.3)
        self.port = self.sock.getsockname()[1]
        self.stop = False
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self) -> None:
        while not self.stop:
            try:
                packet, peer = self.sock.recvfrom(2048)
            except socket.timeout:
                continue
            except OSError:
                return
            try:
                ident, _, qdcount = struct.unpack(">HHH", packet[:6])
                if qdcount != 1 or packet[12] == 0:
                    continue
                i = 12
                while packet[i] != 0:
                    i += 1 + packet[i]
                question = packet[12:i + 5]
                rdata = struct.pack(">H", 10) + b"\xc0\x0c"
                answer = b"\xc0\x0c" + struct.pack(">HHIH", 15, 1, 60, len(rdata)) + rdata
                reply = struct.pack(">HHHHHH", ident, 0x8180, 1, 1, 0, 0) + question + answer
                self.sock.sendto(reply, peer)
            except (struct.error, IndexError):
                continue

    def close(self) -> None:
        self.stop = True
        self.sock.close()


# ── a home with a real vault, and the env the doors read ─────────────────────────────


class Case(unittest.TestCase):
    """One throwaway home, one vault, one server, per test."""

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="gate-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.api = Api()
        self.srv = make_server(self.api)
        self.addCleanup(self.srv.server_close)
        self.addCleanup(self.srv.shutdown)
        self.dns = MxDns()
        self.addCleanup(self.dns.close)
        port = self.srv.server_address[1]

        home = self.tmp / "home"
        sec = home / "hodd/secrets"
        sec.mkdir(parents=True)
        key = sec / "age.key"
        subprocess.run(["age-keygen", "-o", str(key)], check=True,
                       capture_output=True)
        recipient = subprocess.run(["age-keygen", "-y", str(key)], check=True,
                                   capture_output=True, text=True).stdout.strip()
        plain = ("GOOGLE_MCP_CLIENT_ID=fake-client\n"
                 "GOOGLE_MCP_CLIENT_SECRET=fake-secret\n"
                 "SNOTRA_GOOGLE_REFRESH_TOKEN=fake-refresh\n")
        subprocess.run(["age", "-e", "-r", recipient, "-o", str(sec / "platform.env.age")],
                       input=plain.encode(), check=True)

        self.home = home
        self.state = self.tmp / "state"
        self.runes = self.tmp / "runes.md"
        self.env = {
            **os.environ,
            "YMIR_HOME": str(home),
            "XDG_STATE_HOME": str(self.state),
            "XDG_CONFIG_HOME": str(self.tmp / "config"),
            "BROKK_HOME": str(ROOT),
            "BROKK_RUNES_FILE": str(self.runes),
            "YMIR_OPERATOR": "the-allfather",
            "YMIR_GMAIL_API_BASE": f"http://127.0.0.1:{port}/gmail/v1",
            "YMIR_CALENDAR_API_BASE": f"http://127.0.0.1:{port}/calendar/v3",
            "YMIR_OAUTH_TOKEN_URL": f"http://127.0.0.1:{port}/token",
            "GNA_DNS_SERVER": f"127.0.0.1:{self.dns.port}",
        }

    # helpers ---------------------------------------------------------------------

    def run_script(self, script: Path, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(["bash", str(script), *args], capture_output=True,
                              text=True, env=self.env, timeout=120)

    def draft(self, did: str, body: bytes) -> None:
        self.api.drafts[did] = body

    def approve(self, key: str) -> subprocess.CompletedProcess:
        return self.run_script(APPROVE, "approve", key)

    def ledger(self) -> str:
        return self.runes.read_text(encoding="utf-8") if self.runes.is_file() else ""


# ── hole 1: the mail door ────────────────────────────────────────────────────────────


class MailGate(Case):
    def test_1_unapproved_draft_is_refused_and_the_refusal_is_recorded(self):
        self.draft("r-1", b"To: partner@example.com\r\nSubject: Example4\r\n\r\nhello\r\n")
        r = self.run_script(MAIL, "send", "r-1")
        self.assertNotEqual(r.returncode, 0, r.stdout)
        self.assertIn("NOT APPROVED", r.stderr)
        self.assertEqual(self.api.sends, [], "the door opened the send socket without the word")
        self.assertIn("REFUSED mail r-1", self.ledger(), "the refusal was not carved into the Runes")

    def test_2_an_approved_draft_sends_exactly_once_and_a_second_send_is_refused(self):
        self.draft("r-2", b"To: partner@example.com\r\nSubject: Example4\r\n" + LETTER_MARK + b"\r\nhello\r\n")
        self.assertEqual(self.approve("r-2").returncode, 0)

        first = self.run_script(MAIL, "send", "r-2")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertTrue(first.stdout.startswith("sent\t"), first.stdout)
        self.assertEqual(self.api.sends, ["r-2"])

        second = self.run_script(MAIL, "send", "r-2")
        self.assertNotEqual(second.returncode, 0, "the same word released the letter twice")
        self.assertIn("ALREADY SENT", second.stderr)
        self.assertEqual(self.api.sends, ["r-2"], "a replay reached the send socket")
        self.assertIn("REFUSED mail r-2", self.ledger())
        self.assertIn("SPENT mail r-2", self.ledger())

    def test_3_a_draft_edited_after_approval_is_refused_as_stale(self):
        self.draft("r-3", b"To: partner@example.com\r\nSubject: Example4\r\n" + LETTER_MARK + b"\r\nhello\r\n")
        self.assertEqual(self.approve("r-3").returncode, 0)
        self.draft("r-3", b"To: partner@example.com\r\nSubject: Example4\r\n" + LETTER_MARK + b"\r\nhello, and one more thing\r\n")

        r = self.run_script(MAIL, "send", "r-3")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("STALE", r.stderr)
        self.assertEqual(self.api.sends, [])
        self.assertIn("REFUSED mail r-3: STALE", self.ledger())

    def _drafted(self, *args: str) -> bytes:
        """Draft with --dry-run and return the exact bytes the door would have sent.

        --dry-run writes the .eml and posts nothing, so this needs no stand-in draft endpoint; the only
        thing it asks the network for is the recipient's MX, which is why a machine with no resolver
        SKIPs rather than failing (Rule 25: a clean skip is a pass, and it says which).
        """
        r = self.run_script(MAIL, "draft", *args, "--dry-run")
        self.assertEqual(r.returncode, 0, r.stderr)
        line = [l for l in r.stdout.splitlines() if l.startswith("eml\t")]
        self.assertTrue(line, f"the door printed no draft path: {r.stdout}{r.stderr}")
        return Path(line[-1].split("\t", 1)[1]).read_bytes()

    def test_5_a_letter_is_dressed_by_default(self):
        """The words are the caller's; the dress is the house's, and nobody has to remember it."""
        body = self.tmp / "letter.md"
        body.write_text("Hi partner,\n\nA sentence with **weight**.\n\nThe house\n", encoding="utf-8")
        raw = self._drafted("--to", "partner@letters.test", "--subject", "A plain letter",
                            "--body", str(body), "--footer", "Example9 \u00b7 sent from the house")
        message = BytesParser(policy=policy.default).parsebytes(raw)
        self.assertEqual(message.get_content_type(), "multipart/alternative", "the letter went out undressed")
        parts = {p.get_content_type(): p.get_content()
                 for p in message.walk() if p.get_content_maintype() != "multipart"}
        self.assertIn("text/html", parts, "there is no HTML half in the message")
        self.assertIn("A sentence with", parts["text/plain"])
        self.assertIn("<strong>weight</strong>", parts["text/html"], "the words were not dressed, they were changed")
        self.assertIn("Example9 \u00b7 sent from the house", parts["text/html"], "the footer never reached the letter")
        for demo in ("htmlemail.io", "Company Inc", "This is preheader text"):
            self.assertNotIn(demo, parts["text/html"], f"a vendored demo line travelled with a real letter: {demo}")

    def test_6_plain_is_the_deliberate_opt_out(self):
        body = self.tmp / "plain.md"
        body.write_text("Machine to machine. No paragraph needs a typeface.\n", encoding="utf-8")
        raw = self._drafted("--to", "partner@letters.test", "--subject", "A bare note",
                            "--body", str(body), "--plain", "--undressed", "a test note needs no typeface (plan 322)")
        message = BytesParser(policy=policy.default).parsebytes(raw)
        self.assertEqual(message.get_content_type(), "text/plain", "--plain still carried an HTML half")

    def test_7_a_reply_joins_the_thread_it_answers(self):
        """--reply-to sets In-Reply-To, References and the threadId, and defaults the subject to Re: <theirs>."""
        body = self.tmp / "reply.md"
        body.write_text("Agreed, and one question.\n", encoding="utf-8")
        r = self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--body", str(body),
                            "--plain", "--undressed", "a test note needs no typeface (plan 322)", "--reply-to", "m-orig")
        self.assertEqual(r.returncode, 0, r.stderr)
        did = r.stdout.split("\t")[1]
        message = BytesParser(policy=policy.default).parsebytes(self.api.drafts[did])
        self.assertEqual(message["In-Reply-To"], "<orig@example.test>")
        self.assertEqual(message["References"], "<first@example.test> <orig@example.test>")
        self.assertEqual(message["Subject"], "Re: The plan for the quarter")
        self.assertEqual(self.api.draft_threads[did], "t-1", "the draft was not placed in the thread")

    def test_8_a_reply_keeps_an_explicit_subject_and_refuses_an_unknown_message(self):
        body = self.tmp / "reply.md"
        body.write_text("Short answer.\n", encoding="utf-8")
        raw = self._drafted("--to", "partner@letters.test", "--body", str(body), "--plain", "--undressed", "a test note needs no typeface (plan 322)",
                            "--subject", "Re: our own words", "--reply-to", "m-orig")
        message = BytesParser(policy=policy.default).parsebytes(raw)
        self.assertEqual(message["Subject"], "Re: our own words")
        self.assertEqual(message["In-Reply-To"], "<orig@example.test>")
        r = self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--body", str(body),
                            "--plain", "--undressed", "a test note needs no typeface (plan 322)", "--reply-to", "m-missing")
        self.assertNotEqual(r.returncode, 0, "a reply to a message that does not exist was drafted")
        self.assertIn("could not be read", r.stderr)

    def test_9_from_sends_as_an_accepted_address_and_refuses_any_other(self):
        """--from (plan 397): the sender is one Gmail lists as sendable, or the letter is not drafted."""
        body = self.tmp / "from.md"
        body.write_text("From the second address.\n", encoding="utf-8")
        plain = ("--plain", "--undressed", "a test note needs no typeface (plan 322)")
        raw = self._drafted("--to", "partner@letters.test", "--subject", "Sent as the alias",
                            "--body", str(body), *plain, "--from", "operator@second.example")
        message = BytesParser(policy=policy.default).parsebytes(raw)
        self.assertEqual(message["From"], "The Operator <operator@second.example>")
        raw = self._drafted("--to", "partner@letters.test", "--subject", "Named by hand",
                            "--body", str(body), *plain, "--from", "Ops Desk <OPERATOR@example.com>")
        self.assertEqual(BytesParser(policy=policy.default).parsebytes(raw)["From"], "Ops Desk <operator@example.com>")
        raw = self._drafted("--to", "partner@letters.test", "--subject", "No sender named",
                            "--body", str(body), *plain)
        self.assertIsNone(BytesParser(policy=policy.default).parsebytes(raw)["From"], "a From appeared that nobody asked for")
        for bad, why in (("stranger@elsewhere.example", "may not send as"), ("pending@third.example", "waiting for confirmation")):
            r = self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--subject", "Refused",
                                "--body", str(body), *plain, "--from", bad, "--dry-run")
            self.assertNotEqual(r.returncode, 0, f"a letter was drafted as {bad}")
            self.assertIn(why, r.stderr)
            self.assertIn("operator@second.example", r.stderr, "the refusal did not list the addresses it may send as")

    def test_4_the_gate_is_a_verb_of_the_door_not_a_caller_habit(self):
        """`send` must not depend on anyone remembering to call `check` first."""
        text = (MAIL_REAL if MAIL_REAL.is_file() else MAIL).read_text(encoding="utf-8")
        send_body = text.split("send(){", 1)[1].split("\ndiscard(){", 1)[0]
        self.assertIn("gate mail", send_body, "the approval check is not inside the send door")
        self.assertLess(send_body.index("gate mail"), send_body.index("drafts/send"),
                        "the door asks for the send before it asks for the word")


# ── a second mailbox of its own (plan 397 step 2) ────────────────────────────────────


class SecondMailbox(Case):
    """An address that is its own account in the register is drafted, read, sent and discarded there."""

    ADDR = "operator@other.example"
    ROW = ("  - id: operator@other.example\n    grant: OTHER_GRANT\n"
           "    client: OTHER_CLIENT\n    client_secret: OTHER_SECRET\n")
    DEFAULT_ROW = ("  - id: operator@example.com\n    grant: SNOTRA_GOOGLE_REFRESH_TOKEN\n"
                   "    client: GOOGLE_MCP_CLIENT_ID\n    client_secret: GOOGLE_MCP_CLIENT_SECRET\n")
    PLAIN = ("--plain", "--undressed", "a test note needs no typeface (plan 322)")

    def setUp(self) -> None:
        super().setUp()
        self.api.second = Api()
        self.api.second.send_as = [{"sendAsEmail": self.ADDR, "displayName": "Other Desk", "isPrimary": True}]
        self.vault(second=True)
        self.register("accounts:\n" + self.DEFAULT_ROW + self.ROW)
        self.body = self.tmp / "note.md"
        self.body.write_text("A note.\n", encoding="utf-8")

    def vault(self, second: bool, default: bool = True) -> None:
        sec = self.home / "hodd/secrets"
        recipient = subprocess.run(["age-keygen", "-y", str(sec / "age.key")], check=True,
                                   capture_output=True, text=True).stdout.strip()
        plain = ""
        if default:
            plain += ("GOOGLE_MCP_CLIENT_ID=fake-client\nGOOGLE_MCP_CLIENT_SECRET=fake-secret\n"
                      "SNOTRA_GOOGLE_REFRESH_TOKEN=fake-refresh\n")
        if second:
            plain += "OTHER_CLIENT=second-client\nOTHER_SECRET=second-secret\nOTHER_GRANT=second-refresh\n"
        subprocess.run(["age", "-e", "-r", recipient, "-o", str(sec / "platform.env.age")],
                       input=(plain or "UNRELATED=1\n").encode(), check=True)

    def register(self, text: str) -> None:
        path = self.home / "hodd/memory/mail/accounts.yaml"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def make(self, subject: str, *extra: str) -> subprocess.CompletedProcess:
        return self.run_script(MAIL, "draft", "--to", "partner@letters.test", "--subject", subject,
                               "--body", str(self.body), *self.PLAIN, *extra)

    def made(self, subject: str, *extra: str) -> str:
        r = self.make(subject, *extra)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.split("\t")[1]

    def record(self, did: str) -> Path:
        return self.state / "ymir/mail-drafts" / did

    def nothing_drafted(self) -> None:
        self.assertEqual((self.api.drafts, self.api.second.drafts), ({}, {}))

    def test_1_a_letter_from_each_account_lands_in_that_mailbox(self):
        first = self.made("From the default", "--from", "operator@example.com")
        bare = self.made("No sender named")
        other = self.made("From the other", "--from", self.ADDR)
        self.assertEqual(sorted(self.api.drafts), sorted([first, bare]))
        self.assertEqual(list(self.api.second.drafts), [other])
        message = BytesParser(policy=policy.default).parsebytes(self.api.second.drafts[other])
        self.assertEqual(message["From"], f"Other Desk <{self.ADDR}>")
        self.assertEqual(self.record(other).read_text().strip(), self.ADDR)
        self.assertFalse(self.record(first).exists(), "the default mailbox needs no record")
        self.assertFalse(self.record(bare).exists())

    def test_2_raw_approve_send_and_discard_reach_the_drafts_own_mailbox(self):
        did = self.made("Approve me", "--from", self.ADDR)
        raw = self.run_script(MAIL, "raw", did)
        self.assertEqual(raw.returncode, 0, raw.stderr)
        self.assertIn("Subject: Approve me", raw.stdout)
        refused = self.run_script(MAIL, "send", did)
        self.assertNotEqual(refused.returncode, 0)
        self.assertEqual(self.api.second.sends, [], "sent without the word")
        self.assertEqual(self.approve(did).returncode, 0)
        sent = self.run_script(MAIL, "send", did)
        self.assertEqual(sent.returncode, 0, sent.stderr)
        self.assertEqual((self.api.second.sends, self.api.sends), ([did], []))
        again = self.run_script(MAIL, "send", did)
        self.assertIn("ALREADY SENT", again.stderr)

        gone = self.made("Throw me away", "--from", self.ADDR)
        r = self.run_script(MAIL, "discard", gone)
        self.assertTrue(r.stdout.startswith("discarded\t"), r.stdout + r.stderr)
        self.assertNotIn(gone, self.api.second.drafts)
        self.assertFalse(self.record(gone).exists())

    def test_3_an_unknown_account_is_refused_and_nothing_is_drafted(self):
        r = self.make("Refused", "--from", "operator@nowhere.example")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("may not send as operator@nowhere.example", r.stderr)
        self.assertIn("connect.sh setup --account operator@nowhere.example", r.stderr)
        self.nothing_drafted()

    def test_4_an_account_waiting_for_its_sign_in_is_refused_never_replaced(self):
        self.register("accounts:\n" + self.DEFAULT_ROW + "pending:\n" + self.ROW)
        self.vault(second=False)
        r = self.make("Too early", "--from", self.ADDR)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(f"connect.sh setup --account {self.ADDR}", r.stderr)
        self.assertIn("OTHER_GRANT", r.stderr)
        self.nothing_drafted()
        self.vault(second=True)  # the sign-in happened: the pending row's keys now answer
        did = self.made("Now it works", "--from", self.ADDR)
        self.assertEqual(list(self.api.second.drafts), [did])

    def test_5_a_draft_whose_account_cannot_be_reached_never_falls_back(self):
        did = self.made("Mine", "--from", self.ADDR)
        self.register("accounts:\n" + self.DEFAULT_ROW)
        r = self.run_script(MAIL, "raw", did)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no longer names", r.stderr)
        self.register("accounts:\n" + self.DEFAULT_ROW + self.ROW)
        self.vault(second=False)
        r = self.run_script(MAIL, "discard", did)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no grant for", r.stderr)

    def test_6_an_unreadable_register_and_an_imap_account_are_refused(self):
        self.register("accounts:\n  - id: [unclosed\n")
        r = self.make("Broken", "--from", self.ADDR)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("register could not be read", r.stderr)
        self.register("accounts:\n  - id: operator@other.example\n    transport: imap\n")
        r = self.make("Read only", "--from", self.ADDR)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("read over imap", r.stderr)
        self.nothing_drafted()


# ── hole 2: the calendar door ────────────────────────────────────────────────────────


class CalendarGate(Case):
    ARGS = ("--title", "Example4 review", "--start", "2026-10-30T10:00:00",
            "--end", "2026-10-30T10:30:00")

    def create(self, *extra: str) -> subprocess.CompletedProcess:
        return self.run_script(CAL, "create", *self.ARGS, *extra)

    def test_1_an_invite_with_attendees_mails_nobody_without_the_word(self):
        r = self.create("--attendees", "partner@example.com")
        self.assertEqual(r.returncode, 3, r.stderr)
        self.assertIn("REFUSED", r.stderr)
        self.assertEqual(self.api.events, [], "an event was posted and Google mailed the attendee")
        self.assertIn("REFUSED event evt-2026_10_30T10_00_00", self.ledger())
        held = self.state / "ymir/approvals/pending/evt-2026_10_30T10_00_00.json"
        self.assertTrue(held.is_file(), "the body was not held for the operator to read")

    def test_2_an_approved_invite_sets_sendUpdates_all_and_is_spent_once(self):
        self.create("--attendees", "partner@example.com")
        key = "evt-2026_10_30T10_00_00"
        self.assertEqual(self.run_script(APPROVE, "approve-event", key).returncode, 0)

        r = self.create("--attendees", "partner@example.com")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.api.events), 1)
        self.assertEqual(self.api.events[0]["sendUpdates"], "all")
        self.assertEqual(self.api.events[0]["body"]["attendees"][0]["email"], "partner@example.com")
        self.assertIn("mail\tall", r.stdout)

        again = self.create("--attendees", "partner@example.com")
        self.assertEqual(again.returncode, 3, "the same word released a second invitation")
        self.assertIn("ALREADY SENT", again.stderr)
        self.assertEqual(len(self.api.events), 1)

    def test_3_an_event_edited_after_approval_is_refused_as_stale(self):
        self.create("--attendees", "partner@example.com")
        key = "evt-2026_10_30T10_00_00"
        self.assertEqual(self.run_script(APPROVE, "approve-event", key).returncode, 0)

        r = self.run_script(CAL, "create", "--title", "Example4 review — and pricing",
                            "--start", "2026-10-30T10:00:00", "--end", "2026-10-30T10:30:00",
                            "--attendees", "partner@example.com")
        self.assertEqual(r.returncode, 3)
        self.assertIn("STALE", r.stderr)
        self.assertEqual(self.api.events, [])

    def test_4_an_event_without_attendees_mails_nobody_and_needs_no_word(self):
        r = self.create()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.api.events[0]["sendUpdates"], "none")
        self.assertIn("mail\tnone", r.stdout)

    def test_5_a_cancel_mails_nobody_unless_it_is_approved_too(self):
        quiet = self.run_script(CAL, "cancel", "e-1")
        self.assertEqual(quiet.returncode, 0, quiet.stderr)
        self.assertEqual(self.api.cancels[0]["sendUpdates"], "none")

        noisy = self.run_script(CAL, "cancel", "e-2", "--notify")
        self.assertEqual(noisy.returncode, 3, "a cancellation notice left without the word")
        self.assertEqual(len(self.api.cancels), 1)

        key = "evt-e-2-cancel"
        self.assertEqual(self.run_script(APPROVE, "approve-event", key).returncode, 0)
        loud = self.run_script(CAL, "cancel", "e-2", "--notify")
        self.assertEqual(loud.returncode, 0, loud.stderr)
        self.assertEqual(self.api.cancels[-1]["sendUpdates"], "all")

    def test_6_the_default_value_is_none_in_the_tool_itself(self):
        """A default that only the tests see is not a default: read the door."""
        text = (CAL_REAL if CAL_REAL.is_file() else CAL).read_text(encoding="utf-8")
        self.assertNotIn("sendUpdates=all\"", text, "an unapproved sendUpdates=all is still spellable")
        self.assertIn('local send_updates="none"', text)
        self.assertEqual(text.count("send_updates=\"all\""), 2,
                         "sendUpdates=all must be set in exactly the two approved branches")


# ── hole 3: what is owed, not built ──────────────────────────────────────────────────


class GnaOwed(Case):
    def test_1_gnas_own_ward_still_holds(self):
        r = subprocess.run([sys.executable, str(ROOT / "bin/mail/tests/test_gna.py"),
                            "NoSendCapability"],
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stderr[-2000:])

    def test_2_no_door_here_can_send_around_the_gate(self):
        """Every send in the tree names the approval door — the debt is stamped, not widened."""
        offenders = []
        for path in (ROOT / "bin").rglob("*"):
            if not path.is_file() or path.suffix not in (".sh", ".py"):
                continue
            text = path.read_text(encoding="utf-8", errors="replace")
            # A SEND IS A CALL, NOT A SENTENCE. Measured 2026-11-09: this scan matched
            # `bin/collab/letter.sh` because its HEADER names the command a human would run to
            # send — a door that only drafts was reported as a door that sends around the gate.
            # Comments are stripped before the scan, so prose cannot fail a gate and a real call
            # still can.
            code = "\n".join(ln for ln in text.splitlines()
                             if not ln.lstrip().startswith(("#", "//", "*"))
                             and not re.match(r"\s*(printf|echo|say|log|note)\b", ln))
            if re.search(r"mail-send\.sh\"?\s+send\b", code) and path.name not in {
                    "mail-send.sh", "snotra-approve.sh", "meet.sh"}:
                if "gate mail" not in text and "snotra-approve.sh" not in text:
                    offenders.append(str(path.relative_to(ROOT)))
        self.assertEqual(offenders, [], f"a door sends without asking the gate: {offenders}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
