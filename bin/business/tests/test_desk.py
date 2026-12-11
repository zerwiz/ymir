#!/usr/bin/env python3
"""The business desk: its walls, its bot, its speech, its mail and its door (plan 392, B-1 to B-5).

Everything runs against a throwaway home, a stand-in Hermes and a stand-in Telegram. Nothing real is dialled.
"""
import asyncio
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import SimpleNamespace

HERE = Path(__file__).resolve().parent
DESK = HERE.parent
TMP = Path(tempfile.mkdtemp(prefix="desk-test-"))
os.environ.update(YMIR_HOME=str(TMP / "home"), HOME=str(TMP / "user"), YMIR_HOST="box",
                  XDG_STATE_HOME=str(TMP / "xdg"), YMIR_APPS_HOME=str(TMP / "apps"))
for name in ("YMIR_HOARD", "YMIR_ROLE", "YMIR_FLEET_REGISTRY", "YMIR_BUSINESS_PLACE", "HERMES_BIN"):
    os.environ.pop(name, None)
sys.path.insert(0, str(DESK))
sys.path.insert(0, str(DESK / "plugin"))
sys.path.insert(0, str(DESK.parent / "mail"))
import desk  # noqa: E402
import letters  # noqa: E402
import web  # noqa: E402
import mail_mcp  # noqa: E402

HOME = TMP / "home"
TOKEN = "999999:test-token-not-real"
SENT: list = []


class Telegram(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        SENT.append((self.path, urllib.parse.parse_qs(body)))
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"ok": true}')

    def log_message(self, *_):
        pass


SERVER = ThreadingHTTPServer(("127.0.0.1", 0), Telegram)
threading.Thread(target=SERVER.serve_forever, daemon=True).start()
os.environ["YMIR_TELEGRAM_API_BASE"] = f"http://127.0.0.1:{SERVER.server_port}"

HERMES = TMP / "hermes"
HERMES.write_text("""#!/usr/bin/env bash
if [ "$1 $2" = "tools list" ]; then
  printf 'Built-in toolsets (%s):\\n  x disabled  terminal  T\\n' "$4"
  case "$4" in telegram) printf '  v enabled  memory  M\\n  v enabled  todo  T\\n  v enabled  clarify  C\\n' ;; esac
  [ -n "$(cat "$HERMES_HOME/../leak" 2>/dev/null)" ] && printf '  v enabled  terminal  T\\n'
  [ "$4" = cron ] || printf 'MCP servers:\\n  desk-mail  all tools enabled\\n'
  exit 0
fi
if [ "$1" = chat ]; then
  cat > "$HERMES_HOME/../prompt"; env > "$HERMES_HOME/../env"
  [ -e "$HERMES_HOME/../broken" ] && exit 7
  echo "Summary: one letter, a draft is saved."; exit 0
fi
exit 9
""")
HERMES.chmod(0o755)


def put(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def configure(**extra):
    cfg = {"app": "demo", "name": "Desk", "hermes": str(HERMES), "place": str(TMP / "place"),
           "model": {"default": "m", "provider": "custom"}, **extra}
    put(HOME / "config/business.yaml", json.dumps(cfg))
    return desk.config()


class Base(unittest.TestCase):
    def setUp(self):
        subprocess.run(["rm", "-rf", str(HOME), str(TMP / "place")], check=True)
        SENT.clear()
        put(HOME / "hodd/identity/operator.yaml",
            "telegram: {user_id: 111111}\nallfather: {display: Operator Name}\n")
        put(HOME / "hodd/secrets/business.env", f"BUSINESS_TELEGRAM_BOT_TOKEN={TOKEN}\nSPEECH_KEY=sk-test\n")
        self.cfg = configure()


class Walls(Base):
    def rendered(self):
        home = desk.render(self.cfg)
        return home, desk.read_yaml(home / "config.yaml")

    def test_no_platform_holds_a_terminal_or_file_tool(self):
        home, c = self.rendered()
        self.assertEqual(c["platform_toolsets"], {"telegram": ["clarify", "memory", "todo", "desk-mail"],
                                                  "cli": ["desk-mail"], "cron": ["no_mcp"]})
        for barred in ("terminal", "file", "code_execution", "delegation", "cronjob", "skills", "web", "browser"):
            self.assertIn(barred, c["agent"]["disabled_toolsets"])
        self.assertEqual(list(c["mcp_servers"]), ["desk-mail"])
        self.assertEqual(c["quick_commands"], {})

    def test_the_operator_alone_and_without_admin_commands(self):
        home, c = self.rendered()
        env = (home / ".env").read_text()
        self.assertIn("TELEGRAM_ALLOWED_USERS=111111\n", env)
        self.assertIn("GATEWAY_ALLOW_ALL_USERS=false", env)
        extra = c["platforms"]["telegram"]["extra"]
        self.assertEqual(extra["allow_admin_from"], ["0"])
        self.assertEqual(extra["user_allowed_commands"], ["help", "new", "stop"])
        self.assertEqual(c["unauthorized_dm_behavior"], "ignore")

    def test_files_leave_only_from_the_outbox_and_secrets_are_private(self):
        home, c = self.rendered()
        self.assertEqual(c["gateway"], {"strict": True, "trust_recent_files": False,
                                        "media_delivery_allow_dirs": [str(TMP / "place/outbox")]})
        self.assertEqual(c["terminal"]["cwd"], str(TMP / "place/workspace"))
        self.assertEqual((home / ".env").stat().st_mode & 0o777, 0o600)
        self.assertEqual((TMP / "place").stat().st_mode & 0o777, 0o700)

    def test_the_walls_hold_and_a_leak_is_refused(self):
        home, _ = self.rendered()
        desk.walls(self.cfg, home)
        put(TMP / "place/leak", "yes")
        with self.assertRaisesRegex(desk.Refused, "past the wall.*terminal"):
            desk.walls(self.cfg, home)

    def test_unreadable_tool_list_is_a_refusal(self):
        with self.assertRaises(desk.Refused):
            desk.parse_tools("something new\n")

    def test_the_gateway_inherits_no_callers_secret(self):
        os.environ["SOME_API_KEY"] = "leak"
        try:
            self.assertNotIn("SOME_API_KEY", desk.desk_env(TMP / "h"))
        finally:
            del os.environ["SOME_API_KEY"]


class Bot(Base):
    def test_no_token_is_off_not_a_crash(self):
        put(HOME / "hodd/secrets/business.env", "OTHER=1\n")
        with self.assertRaises(desk.Unconfigured):
            desk.render(self.cfg)
        self.assertEqual(desk.main(["render"]), 0)

    def test_another_gateways_bot_is_refused(self):
        put(HOME / "hodd/secrets/platform.env", "SKIRNIR_TELEGRAM_BOT_TOKEN=999999:other\n")
        with self.assertRaisesRegex(desk.Refused, "bot of its own"):
            desk.bot_token(self.cfg)

    def test_no_operator_id_means_no_bot(self):
        put(HOME / "hodd/identity/operator.yaml", "telegram: [a-handle]\n")
        with self.assertRaisesRegex(desk.Unconfigured, "telegram.user_id"):
            desk.operator_id()


class Speech(Base):
    def test_none_configured_says_off(self):
        home = desk.render(self.cfg)
        c = desk.read_yaml(home / "config.yaml")
        self.assertEqual(c["stt"], {"enabled": False})
        self.assertFalse(c["voice"]["auto_tts"])
        self.assertIn("Voice is off", (home / "SOUL.md").read_text())

    def test_any_hosted_provider_passes_through(self):
        cfg = configure(voice={"stt": {"provider": "someone", "key": "SPEECH_KEY", "settings": {"model": "x"}},
                               "tts": {"provider": "another", "key": "SPEECH_KEY"}})
        home = desk.render(cfg)
        c = desk.read_yaml(home / "config.yaml")
        self.assertEqual(c["stt"], {"enabled": True, "provider": "someone", "someone": {"model": "x"}})
        self.assertEqual(c["tts"], {"provider": "another"})
        self.assertTrue(c["voice"]["auto_tts"])
        self.assertIn("SPEECH_KEY=sk-test", (home / ".env").read_text())

    def test_a_model_on_this_machine_is_refused(self):
        for provider in ("local", "piper", "command"):
            with self.assertRaisesRegex(desk.Refused, "hosted provider or none"):
                desk.speech({"voice": {"stt": {"provider": provider}}})

    def test_a_missing_key_turns_that_side_off(self):
        voice = desk.speech(configure(voice={"stt": {"provider": "someone", "key": "ABSENT"}}))
        self.assertIsNone(voice["stt"])
        self.assertIn("ABSENT", voice["why"]["stt"])


class Door(Base):
    def event(self, user="111111", chat="dm", kind="text", platform="telegram"):
        source = SimpleNamespace(platform=platform, chat_type=chat, user_id=user, chat_id=user)
        return SimpleNamespace(source=source, message_type=kind)

    def plugin(self, voice=False):
        home = desk.render(self.cfg)
        import importlib.util
        path = home / "plugins" / desk.PLUGIN / "__init__.py"
        spec = importlib.util.spec_from_file_location("door", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        if voice:
            put(path.with_name("desk.json"), json.dumps({"operator": "111111", "voice": True}))
        return module

    def test_strangers_and_groups_are_dropped(self):
        door = self.plugin().door
        self.assertEqual(door(event=self.event(user="222"))["action"], "skip")
        self.assertEqual(door(event=self.event(chat="group"))["action"], "skip")
        self.assertEqual(door(event=self.event(platform="slack"))["action"], "skip")
        self.assertIsNone(door(event=self.event()))

    def test_a_voice_note_with_voice_off_is_answered_plainly(self):
        module, said = self.plugin(), []

        async def send(chat, text):
            said.append((chat, text))

        async def go():
            gateway = SimpleNamespace(adapters={"telegram": SimpleNamespace(send=send)})
            result = module.door(event=self.event(kind="voice"), gateway=gateway)
            await asyncio.sleep(0)
            return result

        self.assertEqual(asyncio.run(go())["action"], "skip")
        self.assertEqual(said, [("111111", module.VOICE_OFF)])
        self.assertIsNone(self.plugin(voice=True).door(event=self.event(kind="voice")))


class MailHands(Base):
    def setUp(self):
        super().setUp()
        os.environ["YMIR_BUSINESS_PLACE"] = str(TMP / "place")
        put(TMP / "place/inbox/m1.json", '{"subject": "hello", "from": {"email": "a@example.com"}}')
        put(TMP / "secret.txt", "secret")

    def call(self, tool, **args):
        reply = mail_mcp.answer({"id": 1, "method": "tools/call", "params": {"name": tool, "arguments": args}})
        return reply["result"]["isError"], reply["result"]["content"][0]["text"]

    def test_reads_mail_and_saves_a_draft(self):
        self.assertIn("hello", self.call("mail_read", id="m1")[1])
        failed, text = self.call("draft_letter", to="a@example.com\nBcc: x", subject="Re: hello", body="Hi")
        self.assertFalse(failed)
        draft = next((TMP / "place/outbox").glob("*.md")).read_text()
        self.assertTrue(draft.startswith("DRAFT — not sent\nTo: a@example.com Bcc: x\n"))

    def test_nothing_outside_its_own_place(self):
        (TMP / "place/inbox/link.json").symlink_to(TMP / "secret.txt")
        for bad in ("../../secret", "/etc/passwd", "..", "link"):
            failed, text = self.call("mail_read", id=bad)
            self.assertTrue(failed, bad)
            self.assertNotIn("secret\n", text)
        self.assertTrue(self.call("draft_read", name="../inbox/m1")[0])

    def test_there_is_no_send_tool(self):
        self.assertEqual(sorted(mail_mcp.TOOLS), ["draft_letter", "draft_list", "draft_read", "mail_list", "mail_read"])


class MailRoute(Base):
    ROW = {"account": "o@example.com", "id": "abc/1", "subject": "Invoice", "classification": "invoice",
           "from": {"email": "a@example.com"}, "direction": "in"}

    def setUp(self):
        super().setUp()
        self.cfg = configure(mail={"route": "desk"})

    def test_the_desk_reads_and_tells_the_operator(self):
        ok, detail = desk.deliver_mail([self.ROW])
        self.assertTrue(ok, detail)
        self.assertEqual(SENT[-1][0], f"/bot{TOKEN}/sendMessage")
        self.assertEqual(SENT[-1][1]["chat_id"], ["111111"])
        self.assertIn("Summary", SENT[-1][1]["text"][0])
        self.assertIn("abc_1", (TMP / "place/prompt").read_text())

    def test_a_failed_run_is_said_once_and_stays_pending(self):
        put(TMP / "place/broken", "1")
        self.assertFalse(desk.deliver_mail([self.ROW])[0])
        self.assertFalse(desk.deliver_mail([self.ROW])[0])
        self.assertEqual(len(SENT), 1)
        self.assertIn("could not read", SENT[0][1]["text"][0])
        self.assertTrue((TMP / "place/inbox/abc_1.json").exists())

    def test_the_arm_gets_no_business_mail(self):
        import gna_notify
        put(HOME / "hodd/memory/mail/accounts.yaml", "house:\n  - address: ymir@example.org\n")
        gna_notify.gna_store.ACCOUNTS = HOME / "hodd/memory/mail/accounts.yaml"
        gna_notify.gna_store.MAIL_DIR = HOME / "hodd/memory/mail"
        house = {**self.ROW, "id": "h", "from": {"email": "ymir@example.org"}}
        own, business = gna_notify.split_for_the_desk([self.ROW, house])
        self.assertEqual(([r["id"] for r in own], [r["id"] for r in business]), (["h"], ["abc/1"]))
        self.assertTrue(gna_notify.to_the_desk(business))
        self.assertFalse((HOME / "state/.wake-queue").exists())
        self.assertIn("abc/1", (HOME / "hodd/memory/mail/notified.jsonl").read_text())

    def test_a_failing_desk_wakes_the_arm_once_with_no_mail_text(self):
        import gna_notify
        gna_notify.gna_store.MAIL_DIR = HOME / "hodd/memory/mail"
        put(TMP / "place/broken", "1")
        self.assertFalse(gna_notify.to_the_desk([self.ROW]))
        self.assertFalse(gna_notify.to_the_desk([self.ROW]))
        lines = (HOME / "state/.wake-queue").read_text().splitlines()
        self.assertEqual(len(lines), 1)
        self.assertNotIn("Invoice", lines[0])
        self.assertFalse((HOME / "hodd/memory/mail/notified.jsonl").exists())

    def test_without_the_route_the_arm_keeps_everything(self):
        import gna_notify
        configure()
        self.assertEqual(gna_notify.split_for_the_desk([self.ROW]), ([self.ROW], []))

    def test_off_the_heart_the_mail_waits_unmarked(self):
        import gna_notify
        gna_notify.gna_store.MAIL_DIR = HOME / "hodd/memory/mail"
        put(HOME / "hodd/data/fleet.json", '{"heart": "other", "hosts": {"other": {}, "box": {}}}')
        self.assertTrue(gna_notify.to_the_desk([self.ROW]))
        self.assertFalse((HOME / "hodd/memory/mail/notified.jsonl").exists())
        self.assertEqual(SENT, [])


class Heart(Base):
    def fleet(self, heart):
        put(HOME / "hodd/data/fleet.json", json.dumps(
            {"heart": heart, "hosts": {"box": {}, "main": {"tailnet": "main.example", "user": "op"}}}))

    def test_a_lone_machine_is_its_own_heart(self):
        self.assertTrue(desk.is_heart())

    def test_the_registry_names_the_heart_and_others_stand_down(self):
        self.fleet("main")
        self.assertFalse(desk.is_heart())
        self.assertEqual(desk.main(["telegram"]), 0)
        self.assertEqual(desk.main(["hall"]), 0)

    def test_the_door_is_an_ssh_forward_read_from_the_registry(self):
        self.fleet("main")
        cmd = desk.door_command(self.cfg)
        self.assertEqual(cmd[-1], "op@main.example")
        self.assertIn("127.0.0.1:8787:127.0.0.1:8787", cmd)

    def test_a_hall_off_loopback_is_refused(self):
        put(TMP / "app/.env", "HOST=0.0.0.0\n")
        with self.assertRaisesRegex(desk.Refused, "loopback"):
            desk.loopback_only(TMP / "app")

    def test_the_hall_is_raised_watched_and_ended_when_silent(self):
        app = TMP / "apps/demo/releases/one"
        link = TMP / "apps/demo/current"
        app.mkdir(parents=True, exist_ok=True)
        if not link.is_symlink():
            link.symlink_to(app)
        put(app / "app.yaml", "name: demo\n")
        put(app / "start.sh", 'echo "$1 $HOST $EXTRA" >> "$(dirname "$0")/calls"; [ "$1" != --check ]\n')
        (app / "calls").unlink(missing_ok=True)
        cfg = configure(hall={"env": {"EXTRA": "yes"}})
        self.assertEqual(desk.run_hall(cfg, every=0.01, strikes=2), 1)
        calls = (app / "calls").read_text().split("\n")
        self.assertEqual([c.split()[0] for c in calls if c], ["--headless", "--check", "--check", "--stop"])
        self.assertIn("127.0.0.1 yes", calls[0])


GATE = TMP / "gate"
GATE.write_text(r"""#!/usr/bin/env bash
# a stand-in letters gate: a draft is a file, and `send` demands a word for the current bytes
d="$FAKE_MAIL"; echo "$*" >>"$d/calls"
sum() { printf '%s' "$(cat "$d/$1")" | sha256sum | cut -c1-64; }
case "$1" in
  draft) printf 'To: %s\nSubject: %s\nContent-Type: text/plain; charset=utf-8\n\n%s\n' "$3" "$5" "$(cat "$7")" >"$d/r0"
         printf 'draft\tr0\tx.eml\n' ;;
  raw) cat "$d/$2" ;;
  send) [ "$(sum "$2")" = "$(cat "$d/$2.ok" 2>/dev/null)" ] || { echo "send refused: no word" >&2; exit 1; }
        echo "$2" >>"$d/sent"; printf 'sent\tm1\n' ;;
esac
""")
WORD = TMP / "word"
WORD.write_text(r"""#!/usr/bin/env bash
d="$FAKE_MAIL"
case "$1" in
  approve) h="$(printf '%s' "$(cat "$d/$2")" | sha256sum | cut -c1-64)"; echo "$h" >"$d/$2.ok"
           printf 'approved\tmail\t%s\t%s\n' "$2" "${h:0:16}" ;;
  revoke) : >"$d/$2.ok" ;;
esac
""")
MAILBOX = TMP / "mailbox"
os.environ.update(YMIR_MAIL_SEND=str(GATE), YMIR_MAIL_APPROVE=str(WORD), FAKE_MAIL=str(MAILBOX))


class Letters(Base):
    def setUp(self):
        super().setUp()
        shutil.rmtree(MAILBOX, ignore_errors=True)
        MAILBOX.mkdir()
        self.cfg = configure(letters={"mode": "ask", "labels": {"yes": "Skicka", "no": "Skicka inte"}})
        put(TMP / "place/inbox/18abc.json", '{"id": "18abc"}')
        put(TMP / "place/outbox/one.md", "DRAFT — not sent\nTo: a@example.com\nSubject: Re: hello\n"
            "Reply-To-Id: 18abc\n\nThe words.\n")

    def sent(self):
        return (MAILBOX / "sent").read_text().split() if (MAILBOX / "sent").exists() else []

    def offered(self):
        self.assertEqual(letters.offer(self.cfg), 1)
        return letters.records(self.cfg)[0]

    def test_off_writes_nothing_to_gmail(self):
        self.assertEqual(letters.offer(configure()), 0)
        self.assertEqual(letters.offer(configure(letters={"mode": False})), 0)
        self.assertFalse((MAILBOX / "calls").exists())

    def test_the_operator_sees_the_letter_and_two_buttons_and_nothing_leaves(self):
        record = self.offered()
        said = SENT[-1][1]
        self.assertIn("To: a@example.com", said["text"][0])
        self.assertIn("The words.", said["text"][0])
        keys = json.loads(said["reply_markup"][0])["inline_keyboard"][0]
        self.assertEqual([k["text"] for k in keys], ["✉️ Skicka", "✋ Skicka inte"])
        self.assertEqual(keys[0]["callback_data"], f"desk:y:{record['ref']}")
        self.assertIn("--reply-to 18abc", (MAILBOX / "calls").read_text())
        self.assertEqual(self.sent(), [])
        self.assertEqual(letters.offer(self.cfg), 0)

    def test_yes_sends_that_letter_once(self):
        ref = self.offered()["ref"]
        self.assertTrue(letters.decide(self.cfg, ref, True).startswith("Sent"))
        self.assertIn("old or already answered", letters.decide(self.cfg, ref, True))
        self.assertEqual(self.sent(), ["r0"])

    def test_no_sends_nothing_and_a_later_yes_is_dead(self):
        ref = self.offered()["ref"]
        self.assertTrue(letters.decide(self.cfg, ref, False).startswith("Not sent"))
        letters.decide(self.cfg, ref, True)
        self.assertEqual(self.sent(), [])

    def test_a_letter_changed_after_it_was_seen_does_not_leave(self):
        ref = self.offered()["ref"]
        with open(MAILBOX / "r0", "a") as fh:
            fh.write("P.S. more\n")
        self.assertIn("changed", letters.decide(self.cfg, ref, True))
        self.assertEqual(self.sent(), [])
        self.assertIn("P.S. more", SENT[-1][1]["text"][0])
        self.assertTrue(letters.decide(self.cfg, letters.records(self.cfg)[0]["ref"], True).startswith("Sent"))

    def test_a_handed_draft_is_shown_like_a_desk_draft_and_nothing_leaves(self):
        (TMP / "place/outbox/one.md").unlink()
        got = letters.hand(self.cfg, "To: b@example.com\nSubject: The seats\n\nHello,\nthree seats.\n", "bilskirnir")
        self.assertEqual((got["mode"], got["shown"]), ("ask", 1))
        written = (TMP / "place/outbox" / f"{got['name']}.md").read_text()
        self.assertTrue(written.startswith("DRAFT — not sent\nTo: b@example.com\nSubject: The seats\n"))
        self.assertIn("Handed-By: bilskirnir", written)
        self.assertIn("three seats.", SENT[-1][1]["text"][0])
        self.assertEqual(self.sent(), [])
        ref = letters.records(self.cfg)[0]["ref"]
        self.assertTrue(letters.decide(self.cfg, ref, True).startswith("Sent"))

    def test_a_handed_draft_with_no_address_subject_or_words_is_refused(self):
        for text in ("Subject: x\n\nwords\n", "To: not-an-address\nSubject: x\n\nwords\n",
                     "To: a@example.com, c@example.com\nSubject: x\n\nwords\n",
                     "To: a@example.com\n\nwords\n", "To: a@example.com\nSubject: x\n\n   \n"):
            with self.assertRaises(desk.Refused):
                letters.hand(self.cfg, text)
        self.assertEqual(sorted(p.name for p in (TMP / "place/outbox").glob("*.md")), ["one.md"])

    def test_handing_while_off_writes_nothing_to_gmail(self):
        got = letters.hand(configure(), "To: b@example.com\nSubject: Off\n\nwords\n")
        self.assertEqual((got["mode"], got["shown"]), ("off", 0))
        self.assertFalse((MAILBOX / "calls").exists())

    def test_only_mail_the_desk_was_handed_can_be_answered(self):
        self.assertEqual(letters.answered_id(self.cfg, "../../etc"), "")
        self.assertEqual(letters.answered_id(self.cfg, "unknown"), "")

    def test_a_tap_from_anyone_else_runs_nothing(self):
        home = desk.render(self.cfg)
        import importlib.util
        spec = importlib.util.spec_from_file_location("door2", home / "plugins" / desk.PLUGIN / "__init__.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        ran, replies = [], []
        module._desk = lambda *a: ran.append(a) or "done"

        def update(user, chat="private"):
            async def answer(**_):
                pass

            async def reply(text):
                replies.append(text)
            message = SimpleNamespace(chat=SimpleNamespace(type=chat), reply_text=reply)
            return SimpleNamespace(callback_query=SimpleNamespace(
                data="desk:y:" + "a" * 24, from_user=SimpleNamespace(id=user), message=message, answer=answer))

        asyncio.run(module.pressed(update(222), None))
        asyncio.run(module.pressed(update(111111, "group"), None))
        self.assertEqual(ran, [])
        asyncio.run(module.pressed(update(111111), None))
        self.assertEqual((ran, replies), ([("letter", "yes", "a" * 24)], ["done"]))

    def test_the_door_runs_as_a_command(self):
        out = subprocess.run(["bash", str(DESK / "desk.sh"), "letter", "offer"], capture_output=True, text=True,
                             timeout=120)
        self.assertIn("1 shown", out.stdout, out.stderr)
        ref = letters.records(self.cfg)[0]["ref"]
        out = subprocess.run(["bash", str(DESK / "desk.sh"), "letter", "no", ref], capture_output=True, text=True,
                             timeout=120)
        self.assertIn("Not sent", out.stdout, out.stderr)


class WebFace(Base):
    def setUp(self):
        super().setUp()
        self.rules = TMP / "app-rules"
        put(HOME / "hodd/identity/operator.yaml", "telegram: {user_id: 111111}\nemail: op@example.com\n")
        self.cfg = configure(web={"host": "hall.example.org", "bridge": "127.0.0.1:8470",
                                  "rules": str(self.rules)})

    def test_the_rules_must_name_the_operator_alone(self):
        s = web.settings(self.cfg)
        for text in (None, "", "other.example.org: op@example.com\n",
                     "hall.example.org: op@example.com, x@example.com\n", "hall.example.org: x@example.com\n"):
            self.rules.unlink(missing_ok=True)
            if text is not None:
                put(self.rules, text)
            with self.assertRaises(desk.Refused, msg=text):
                web.check_rules(s)
        put(self.rules, "# mine\nhall.example.org: Op@example.com\n")
        web.check_rules(s)

    def test_the_sign_in_bridge_must_be_on_this_machine(self):
        for bridge in ("192.0.2.10:8470", "0.0.0.0:8470"):
            cfg = configure(web={"host": "hall.example.org", "bridge": bridge, "rules": str(self.rules)})
            with self.assertRaisesRegex(desk.Refused, "this machine", msg=bridge):
                web.settings(cfg)

    def test_the_proxy_asks_the_house_sign_in_and_listens_on_loopback(self):
        text = web.caddyfile(web.settings(self.cfg), 8787, "k")
        for need in ("bind 127.0.0.1", "forward_auth 127.0.0.1:8470",
                     "uri /api/authz?app=hall.example.org", "request_header -Remote-Email",
                     "@stranger not header Remote-Email op@example.com", "respond /mcp* 403",
                     "reverse_proxy 127.0.0.1:8787"):
            self.assertIn(need, text)
        self.assertLess(text.index("forward_auth"), text.index("reverse_proxy @letters"))

    def test_the_letters_page_answers_only_the_proxy_and_its_own_site(self):
        s = web.settings(self.cfg)
        server = ThreadingHTTPServer(("127.0.0.1", 0), web.handler(self.cfg, s, "k"))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        shutil.rmtree(TMP / "place", ignore_errors=True)
        letters.save(self.cfg, {"name": "n", "status": "offered", "ref": "r1", "draft_id": "r0",
                                "text": "To: a@example.com\n\n<script>x</script>"})
        url = f"http://127.0.0.1:{server.server_port}/letters"
        good = {"X-Desk-Key": "k", "Remote-Email": "op@example.com"}

        def ask(headers, path="", data=None):
            try:
                with urllib.request.urlopen(urllib.request.Request(url + path, data=data, headers=headers)) as r:
                    return r.status, r.read().decode()
            except urllib.error.HTTPError as exc:
                return exc.code, ""

        for bad in ({}, {"X-Desk-Key": "k"}, {"Remote-Email": "op@example.com"},
                    {**good, "Remote-Email": "x@example.com"}):
            self.assertEqual(ask(bad)[0], 403)
        code, body = ask(good)
        self.assertEqual(code, 200)
        self.assertIn("&lt;script&gt;", body)
        form = b"ref=r1&answer=n"
        self.assertEqual(ask(good, "/decide", form)[0], 403)
        self.assertEqual(ask({**good, "Origin": "https://evil.example"}, "/decide", form)[0], 403)
        code, body = ask({**good, "Origin": "https://hall.example.org"}, "/decide", form)
        self.assertEqual(code, 200)
        self.assertIn("Not sent", body)


class Notices(Base):
    def test_a_listed_source_goes_to_the_desks_bot(self):
        configure(notices={"sources": ["calendar"]})
        self.assertEqual(desk.main(["notice", "calendar", "Meeting in five minutes"]), 0)
        self.assertEqual(SENT[-1][1]["text"], ["Meeting in five minutes"])
        self.assertEqual(len(list((TMP / "place/inbox").glob("notice-*.json"))), 1)

    def test_an_unlisted_source_is_not_the_desks(self):
        self.assertEqual(desk.main(["notice", "ward", "x"]), 4)
        self.assertEqual(SENT, [])

    def test_a_broken_desk_leaves_the_line_to_the_usual_road(self):
        configure(notices={"sources": ["calendar"]})
        put(HOME / "hodd/secrets/business.env", "OTHER=1\n")
        self.assertEqual(desk.main(["notice", "calendar", "x"]), 4)


class Units(unittest.TestCase):
    def test_both_services_are_registered_for_the_heart(self):
        import yaml
        register = yaml.safe_load((DESK.parents[1] / ".agents/config/units.yaml").read_text())
        rows = {u["name"]: u for u in register["units"] if u["name"].startswith("business-")}
        self.assertEqual(sorted(rows), ["business-hall", "business-telegram", "business-web"])
        for row in rows.values():
            self.assertEqual((row["roles"], row["gate"], row["restart"]), (["heart"], "heart", "on-failure"))


if __name__ == "__main__":
    try:
        unittest.main()
    finally:
        SERVER.shutdown()
        shutil.rmtree(TMP, ignore_errors=True)  # this run's own throwaway home
