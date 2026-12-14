#!/usr/bin/env python3
"""The record doors refuse a request without a bearer token (plan 194).

Hermetic: a throwaway home with its own age key and Runes ledger, a stub door on loopback, the
real ward in front of it, and the real warden reading recorded `tailscale serve` output.
"""
import http.server
import json
import os
import random
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
WARD = os.path.join(ROOT, "bin", "ward", "door_ward.py")
AUDIT = os.path.join(ROOT, "bin", "ward", "security-audit.sh")
SEEN: list[dict] = []


class Door(http.server.BaseHTTPRequestHandler):
    """A record door as it stands today: it answers anybody."""
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length") or 0))
        SEEN.append({"path": self.path, "headers": dict(self.headers), "body": body})
        out = b'{"jsonrpc":"2.0","id":1,"result":{"serverInfo":{"name":"stub"}}}'
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    do_GET = do_POST

    def log_message(self, *a):
        pass


class KeepAliveDoor(Door):
    """The node record doors as measured on 2026-12-12: asked to close, they answer keep-alive and
    hold the socket open."""

    def do_POST(self):
        self.rfile.read(int(self.headers.get("content-length") or 0))
        out = b'{"jsonrpc":"2.0","id":1,"result":{}}'
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(out)))
        self.send_header("connection", "keep-alive")
        self.send_header("keep-alive", "timeout=30")
        self.end_headers()
        self.wfile.write(out)
        self.wfile.flush()
        self.close_connection = False


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


OFFSET = 10000


def free(port: int) -> bool:
    with socket.socket() as s:
        try:
            s.bind(("127.0.0.1", port))
        except OSError:
            return False
    return True


def door_numbers(n: int) -> list[int]:
    """n door ports below the ephemeral range whose ward port (+OFFSET) is free too."""
    found = []
    for p in random.sample(range(11000, 21000), 400):
        if free(p) and free(p + OFFSET):
            found.append(p)
            if len(found) == n:
                return found
    raise AssertionError("no free ports")


def raw(port: int, data: bytes) -> bytes:
    with socket.create_connection(("127.0.0.1", port), timeout=20) as s:
        s.sendall(data)
        out = b""
        try:
            while chunk := s.recv(65536):
                out += chunk
        except OSError:
            pass
        return out


def request(port: int, token: str = "", extra: str = "", body: str = '{"a":1}', host: str = "127.0.0.1") -> bytes:
    auth = f"Authorization: Bearer {token}\r\n" if token else ""
    return raw(port, (f"POST /mcp HTTP/1.1\r\nHost: {host}\r\n{auth}{extra}"
                      f"Content-Length: {len(body)}\r\n\r\n{body}").encode())


def status(reply: bytes) -> str:
    return reply.split(b" ")[1].decode() if reply.startswith(b"HTTP/") else "none"


@unittest.skipUnless(shutil.which("age") and shutil.which("age-keygen"), "age is not installed")
class DoorWard(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp()
        home = os.path.join(cls.tmp, "home")
        os.makedirs(os.path.join(home, "hodd", "secrets"))
        os.makedirs(os.path.join(home, "hodd", "data"))
        subprocess.run(["age-keygen", "-o", os.path.join(home, "hodd", "secrets", "age.key")],
                       check=True, capture_output=True)
        with open(os.path.join(home, "hodd", "data", "fleet.json"), "w") as fh:
            json.dump({"heart": "heartbox", "hosts": {"heartbox": {"roles": ["heart"], "tailnet": "127.0.0.1"},
                                                      "seatbox": {"roles": ["forge"]}}}, fh)
        cls.runes = os.path.join(cls.tmp, "runes.md")
        cls.port, *unused = door_numbers(8)
        unused = [str(p) for p in unused]
        cls.door = http.server.ThreadingHTTPServer(("127.0.0.1", cls.port), Door)
        threading.Thread(target=cls.door.serve_forever, daemon=True).start()
        cls.ward = cls.port + OFFSET
        cls.env = {**os.environ, "HOME": cls.tmp, "YMIR_HOME": home, "YMIR_HOARD": os.path.join(home, "hodd"),
                   "YMIR_FLEET_REGISTRY": os.path.join(home, "hodd", "data", "fleet.json"),
                   "BROKK_HOME": home, "BROKK_RUNES_FILE": cls.runes,
                   "BROKK_RUNES_LOCK": os.path.join(cls.tmp, "runes.lock"), "YMIR_HOST": "heartbox",
                   "YMIR_MCP_WELL_PORT": str(cls.port), "YMIR_CARDS_PORT": unused[0],
                   "YMIR_MCP_SKILLS_PORT": unused[1], "YMIR_MCP_TICKETS_PORT": unused[2],
                   "YMIR_MCP_SNOTRA_PORT": unused[3], "YMIR_A2A_DIRECTORY_PORT": unused[4],
                   "YMIR_HOME_DOOR_PORT": unused[5], "YMIR_PLANE_PORT": unused[6],
                   "YMIR_DOOR_WARD_OFFSET": str(OFFSET)}
        issued = cls.run_ward("issue", "seatbox")
        assert issued.returncode == 0, issued.stderr + issued.stdout
        cls.issue_output = issued.stdout + issued.stderr
        cls.token = cls.run_ward("emit", seat="seatbox").stdout.strip()
        cls.procs = [cls.start("serve", cls.ward)]

    @classmethod
    def tearDownClass(cls):
        for p in cls.procs:
            p.terminate()
            p.wait(timeout=10)
        cls.door.shutdown()
        cls.door.server_close()
        shutil.rmtree(cls.tmp, ignore_errors=True)

    @classmethod
    def run_ward(cls, *args, seat="heartbox"):
        return subprocess.run([sys.executable, WARD, *args], env={**cls.env, "YMIR_HOST": seat},
                              capture_output=True, text=True, timeout=90)

    @classmethod
    def start(cls, verb, port, **env):
        p = subprocess.Popen([sys.executable, WARD, verb], env={**cls.env, **env},
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):
            try:
                socket.create_connection(("127.0.0.1", port), timeout=1).close()
                return p
            except OSError:
                time.sleep(0.1)
        p.terminate()
        raise AssertionError(f"{verb} never listened")

    def ledger(self, needle: str) -> str:
        for _ in range(100):
            try:
                with open(self.runes) as fh:
                    text = fh.read()
            except OSError:
                text = ""
            if needle in text:
                return text
            time.sleep(0.1)
        self.fail(f"no Rune with {needle!r}")

    def test_no_token_is_refused_and_never_reaches_the_door(self):
        before = len(SEEN)
        reply = request(self.ward)
        self.assertEqual(status(reply), "401")
        self.assertIn(b"WWW-Authenticate: Bearer", reply)
        self.assertEqual(len(SEEN), before)
        self.ledger("door-refused")

    def test_wrong_token_is_refused(self):
        before = len(SEEN)
        self.assertEqual(status(request(self.ward, "x" * 43)), "401")
        self.assertEqual(len(SEEN), before)

    def test_the_seats_token_passes_and_is_not_handed_to_the_door(self):
        reply = request(self.ward, self.token)
        self.assertEqual(status(reply), "200")
        self.assertIn(b"serverInfo", reply)
        self.assertNotIn("Authorization", SEEN[-1]["headers"])

    def test_the_door_learns_which_seat_called_and_a_caller_cannot_say_it(self):
        reply = request(self.ward, self.token, extra="X-Ymir-Seat: theheart\r\n")
        self.assertEqual(status(reply), "200")
        seen = [(k.lower(), v) for k, v in SEEN[-1]["headers"].items()]
        self.assertEqual([v for k, v in seen if k == "x-ymir-seat"], ["seatbox"])

    def test_the_plane_is_one_of_the_warded_doors(self):
        env = {k: v for k, v in self.env.items() if k != "YMIR_PLANE_PORT"}
        out = subprocess.run([sys.executable, WARD, "ports"], env=env, capture_output=True, text=True, timeout=30).stdout
        self.assertIn(f"3897 {3897 + OFFSET}", out.splitlines())
        self.assertEqual(SEEN[-1]["body"], b'{"a":1}')

    def test_a_second_request_cannot_ride_on_the_first_ones_token(self):
        before = len(SEEN)
        smuggled = "POST /second HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\n\r\n"
        raw(self.ward, (f"POST /first HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer {self.token}\r\n"
                        f"Content-Length: 0\r\n\r\n{smuggled}").encode())
        time.sleep(0.3)
        self.assertEqual([r["path"] for r in SEEN[before:]], ["/first"])

    def test_a_door_that_says_keep_alive_is_answered_as_close(self):
        """Relayed as keep-alive, the caller's next request is dropped by the ward and reset."""
        door = http.server.ThreadingHTTPServer(("127.0.0.1", 0), KeepAliveDoor)
        door.daemon_threads = True
        threading.Thread(target=door.serve_forever, daemon=True).start()
        local = free_port()
        p = self.start("forward", local, YMIR_HOST="seatbox", YMIR_DOOR_FORWARD_PORT=str(local),
                       YMIR_A2A_DIRECTORY_PORT=str(door.server_address[1]))
        self.procs.append(p)
        try:
            began = time.monotonic()
            reply = request(local)                      # raw() reads until the ward closes
            took = time.monotonic() - began
        finally:
            door.shutdown()
            door.server_close()
        head = reply.split(b"\r\n\r\n")[0].lower()
        self.assertEqual(status(reply), "200")
        self.assertIn(b"connection: close", head)
        self.assertNotIn(b"keep-alive", head)
        self.assertIn(b'"result"', reply)
        self.assertLess(took, 10, "the ward waited on the door's idle timeout")

    def test_a_chunked_body_is_refused(self):
        reply = raw(self.ward, (f"POST /mcp HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer {self.token}\r\n"
                                "Transfer-Encoding: chunked\r\n\r\n0\r\n\r\n").encode())
        self.assertEqual(status(reply), "411")

    def test_loopback_callers_of_the_door_need_nothing(self):
        self.assertEqual(status(request(self.port)), "200")

    def test_issue_is_logged_and_never_prints_or_logs_the_value(self):
        text = self.ledger("door-token-issued")
        self.assertGreaterEqual(len(self.token), 32)
        self.assertNotIn(self.token, text)
        self.assertNotIn(self.token, self.issue_output)

    def test_the_vault_holds_it_sealed(self):
        base = os.path.join(self.env["YMIR_HOARD"], "secrets", "doors.env")
        self.assertTrue(os.path.exists(base + ".age"))
        self.assertFalse(os.path.exists(base))

    def test_issue_twice_is_refused(self):
        self.assertEqual(self.run_ward("issue", "seatbox").returncode, 1)

    def test_rotate_kills_the_old_token_without_a_restart_and_revoke_kills_the_new_one(self):
        self.assertEqual(self.run_ward("issue", "other").returncode, 0)
        old = self.run_ward("emit", seat="other").stdout.strip()
        self.assertEqual(status(request(self.ward, old)), "200")
        self.assertEqual(self.run_ward("rotate", "other").returncode, 0)
        new = self.run_ward("emit", seat="other").stdout.strip()
        self.assertNotEqual(old, new)
        self.assertEqual(status(request(self.ward, old)), "401")
        self.assertEqual(status(request(self.ward, new)), "200")
        self.assertEqual(self.run_ward("revoke", "other").returncode, 0)
        self.assertEqual(status(request(self.ward, new)), "401")
        self.assertEqual(status(request(self.ward, self.token)), "200")
        text = self.ledger("door-token-revoked")
        self.assertIn("door-token-rotated", text)

    def test_the_seat_forward_adds_the_token_and_turns_a_browser_away(self):
        local = free_port()
        # the "heart" is this machine: its a2a directory port is the ward in front of the stub door
        p = self.start("forward", local, YMIR_HOST="seatbox", YMIR_DOOR_FORWARD_PORT=str(local),
                       YMIR_A2A_DIRECTORY_PORT=str(self.ward))
        self.procs.append(p)
        self.assertEqual(status(request(local)), "200")
        self.assertEqual(status(request(local, extra="Origin: https://evil.example\r\n")), "403")
        self.assertEqual(status(request(local, host="rebound.example")), "403")

    def test_check_passes_on_the_ward_and_fails_on_a_bare_door(self):
        self.assertEqual(self.run_ward("check", str(self.ward)).returncode, 0)
        self.assertEqual(self.run_ward("check", str(self.port)).returncode, 1)


class Warden(unittest.TestCase):
    """The warden sees `tailscale serve`, which no `ss` output shows."""

    def audit(self, serve: dict, answers: dict, ss: str = ""):
        with tempfile.TemporaryDirectory() as d:
            files = {"serve.json": json.dumps(serve), "ss.out": "State Local Peer\n" + ss,
                     "sshd-T.out": "passwordauthentication no\n", "authz.out": "ssh-ed25519 AAAA x\n", "watchers.out": "lynis\n",
                     **{f"{k}.out": v + "\n" for k, v in answers.items()}}
            for name, text in files.items():
                with open(os.path.join(d, name), "w") as fh:
                    fh.write(text)
            r = subprocess.run(["bash", AUDIT, "check", "--fixtures", d], capture_output=True, text=True,
                               env={**os.environ, "YMIR_HOME": d, "HOME": d}, timeout=120)
            return r.returncode, r.stdout

    def test_a_serve_straight_to_a_door_fails_the_audit(self):
        rc, out = self.audit({"TCP": {"8317": {"TCPForward": "127.0.0.1:8317"}}}, {"serve-8317": "200"})
        self.assertEqual(rc, 1, out)
        self.assertIn("a tailnet door answers without a token", out)
        self.assertIn("8317", out)

    def test_a_web_serve_that_answers_anybody_fails_the_audit(self):
        rc, out = self.audit({"TCP": {"443": {"HTTPS": True}},
                              "Web": {"h.example:443": {"Handlers": {"/": {"Proxy": "http://127.0.0.1:7777"}}}}},
                             {"serve-7777": "200"})
        self.assertEqual(rc, 1, out)
        self.assertIn("a tailnet door answers without a token", out)

    def test_a_record_door_bound_on_the_tailnet_fails_the_audit(self):
        rc, out = self.audit({}, {"tailnet-8320": "200"},
                             'LISTEN 0 511 100.64.0.1:8320 0.0.0.0:* users:(("node",pid=1,fd=2))\n')
        self.assertEqual(rc, 1, out)
        self.assertIn("a record door bound on the tailnet", out)

    def test_a_warded_serve_passes(self):
        serve = {"TCP": {str(p): {"TCPForward": f"127.0.0.1:{p + 20000}"} for p in (8317, 8319, 8320, 8321, 7777)}}
        rc, out = self.audit(serve, {f"serve-{p + 20000}": "401" for p in (8317, 8319, 8320, 8321, 7777)})
        self.assertNotIn("tailnet door", out)
        self.assertEqual(rc, 0, out)

    def tunnel(self, code: str, switched_off: bool):
        with tempfile.TemporaryDirectory() as d:
            files = {"ss.out": "State Local Peer\n", "sshd-T.out": "passwordauthentication no\n",
                     "authz.out": "ssh-ed25519 AAAA x\n", "watchers.out": "lynis\n",
                     "cloudflared/config-board.yml": "ingress:\n  - hostname: board.example\n    service: http://localhost:9\n",
                     "probe-board.example.out": code + "\n",
                     "config/gimle/services.yaml": "services:\n  - { name: board, url: https://board.example }\n"}
            if switched_off:
                files[".local/state/gimle/switched-off/board"] = "2026-12-14T10:00:00+0100\n"
            for name, text in files.items():
                os.makedirs(os.path.dirname(os.path.join(d, name)), exist_ok=True)
                with open(os.path.join(d, name), "w") as fh:
                    fh.write(text)
            env = {**os.environ, "YMIR_HOME": d, "HOME": d}
            env.pop("GIMLE_SWITCH_DIR", None)
            env.pop("GIMLE_SERVICES_FILE", None)
            r = subprocess.run(["bash", AUDIT, "check", "--fixtures", d], capture_output=True, text=True, env=env,
                               timeout=120)
            return r.stdout

    def test_a_surface_switched_off_at_the_desk_is_no_finding(self):
        self.assertIn("a tunnel is configured but not answering", self.tunnel("530", switched_off=False))
        self.assertNotIn("board.example", self.tunnel("530", switched_off=True))

    def test_a_switched_off_surface_that_answers_without_a_login_is_still_critical(self):
        self.assertIn("a PUBLIC tunnel answers without a login", self.tunnel("200", switched_off=True))


if __name__ == "__main__":
    unittest.main()
