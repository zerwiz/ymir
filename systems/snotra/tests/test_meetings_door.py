#!/usr/bin/env python3
"""The meetings door, end to end on a throwaway home against a stand-in engine on loopback."""
import json
import os
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DOOR = Path(__file__).resolve().parents[1] / "services/vexa/meetings.sh"
STATE = {"status": "active", "calls": []}


class Engine(BaseHTTPRequestHandler):
    def _say(self, code, body):
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        if self.path.startswith("/transcripts/"):
            return self._say(200, {"status": STATE["status"], "segments": [{"speaker": "Ann", "text": "ship it"}]})
        self._say(200, {"running_bots": []})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        STATE["calls"].append(("POST", self.path))
        STATE["sent"] = body
        self._say(201, {"platform": body["platform"], "native_meeting_id": body["native_meeting_id"], "id": 1})

    def do_DELETE(self):
        STATE["calls"].append(("DELETE", self.path))
        STATE["status"] = "completed"
        self._say(200, {})

    def log_message(self, *a):
        pass


class Door(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.srv = ThreadingHTTPServer(("127.0.0.1", 0), Engine)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()
        cls.env = dict(os.environ, YMIR_HOME=cls.tmp.name, YMIR_LOUD_STOP_NOTIFY="0", VEXA_API_KEY="k",
                       VEXA_API_URL="%s://127.0.0.1:%d" % ("http", cls.srv.server_port),
                       VEXA_MACHINE_ENV=os.path.join(cls.tmp.name, "none.env"))

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.tmp.cleanup()

    def door(self, *args, env=None):
        p = subprocess.run(["bash", str(DOOR), *args], capture_output=True, text=True, env=env or self.env)
        return p.returncode, (json.loads(p.stdout) if p.stdout.strip() else {}), p.stderr

    def test_a_meeting_from_send_to_transcript(self):
        rc, sent, err = self.door("send", "https://meet.google.com/abc-defg-hij", "--title", "Road map")
        self.assertEqual(rc, 0, err)
        self.assertEqual((sent["title"], sent["platform"], sent["bot"]), ("Road map", "google_meet", True))
        _, live, _ = self.door("show", sent["id"])
        self.assertEqual(live["live"], ["**Ann:** ship it"])
        self.assertEqual(live["transcript"], "", "nothing is stored while the meeting runs")
        rc, stopped, err = self.door("stop", sent["id"])
        self.assertEqual(rc, 0, err)
        self.assertTrue(stopped["has_transcript"])
        _, done, _ = self.door("show", sent["id"])
        self.assertIn("ship it", done["transcript"])
        _, listed, _ = self.door("list", "--sync")
        self.assertTrue(listed["engine"]["ok"])
        self.assertIn(sent["id"], [m["id"] for m in listed["meetings"]])

    def test_a_jitsi_link_carries_its_own_address(self):
        rc, sent, err = self.door("send", "https://meet.jit.si/SomeRoom", "--title", "Jitsi")
        self.assertEqual(rc, 0, err)
        self.assertEqual((STATE["sent"]["platform"], STATE["sent"]["meeting_url"]), ("jitsi", "https://meet.jit.si/SomeRoom"))
        self.door("stop", sent["id"])
        STATE["status"] = "active"

    def test_refusals(self):
        for args in (["send", "file:///etc/passwd"], ["show", "../x"], ["stop", "nope"]):
            rc, out, err = self.door(*args)
            self.assertEqual((rc, out), (1, {}), args)
            self.assertIn("meetings:", err)

    def test_an_engine_on_another_machine(self):
        """The door passes its words over SSH unharmed. The stand-in ssh runs the far side here."""
        tmp = Path(self.tmp.name)
        far = tmp / "far/ymir-runtime/systems/snotra/services/vexa"
        far.mkdir(parents=True, exist_ok=True)
        (far / "meetings.sh").write_text('printf "%s\\n" "$VEXA_MACHINE|$*" | python3 -c '
                                         "'import json,sys; print(json.dumps({\"got\": sys.stdin.read().strip()}))'\n")
        (tmp / "bin").mkdir(exist_ok=True)
        ssh = tmp / "bin/ssh"
        ssh.write_text('#!/usr/bin/env bash\nwhile [ "$1" = -o ]; do shift 2; done\n'
                       'shift; HOME="%s" bash -c "$1"\n' % (tmp / "far"))
        ssh.chmod(0o755)
        env = dict(self.env, VEXA_MACHINE="farhost", PATH=f"{tmp}/bin:{os.environ['PATH']}")
        rc, out, err = self.door("send", "https://meet.example/a", "--title", "it's \"here\"; $(x)", env=env)
        self.assertEqual(rc, 0, err)
        self.assertEqual(out["got"], '|send https://meet.example/a --title it\'s "here"; $(x)')
        rc, _, err = self.door("list", env=dict(env, VEXA_MACHINE="-oBad"))
        self.assertEqual(rc, 2)

    def test_no_engine_still_lists(self):
        env = dict(self.env, VEXA_API_KEY="", VEXA_API_URL="")
        rc, out, _ = self.door("list", env=env)
        self.assertEqual(rc, 0)
        self.assertFalse(out["engine"]["ok"])
        self.assertIn("set up", out["engine"]["why"])


if __name__ == "__main__":
    unittest.main()
