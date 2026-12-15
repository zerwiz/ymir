#!/usr/bin/env python3
"""door_ward.py - the token ward in front of the record doors (plan 194, move 2).

A door is authorised by a credential in the request, never by the network it arrived on.
The record doors keep listening on loopback and loopback callers on the heart are unchanged.
What `tailscale serve` publishes is THIS ward, on <door port> + 20000, and the ward refuses
every request that does not carry one seat's bearer token. The door behind it receives the request without the
token and with `X-Ymir-Seat: <seat>` (the seat whose token it was; a caller's own header of that name is dropped).
The plane's API is one of the doors (YMIR_PLANE_PORT, 3897), so a seat's runner reaches the heart's plane with its own
door token (plan 259 §15.12).

  door_ward.py run                the unit's door: on a heart, `serve`; on any other seat, `forward`
  door_ward.py serve              the heart: one warded listener per record door
  door_ward.py forward            a seat: a loopback port that adds this seat's token on the way to
                                  the heart's a2a directory (the a2abridge engine sends no header)
  door_ward.py issue <seat>       mint a seat's token into the vault (refused if it holds one)
  door_ward.py rotate <seat>      replace it; the old one stops as soon as the heart reads the vault
  door_ward.py revoke <seat>      remove it
  door_ward.py list               the seats that hold a token (names only)
  door_ward.py emit               THIS seat's token on stdout (for a `!command` reference)
  door_ward.py header             the same as `Bearer <token>`
  door_ward.py ports              "<door port> <ward port>" for every warded door
  door_ward.py check <port>       exit 0 only if 127.0.0.1:<port> refuses a tokenless request (401)

Tokens live in the vault file secrets/doors.env, one key per seat (YMIR_DOOR_TOKEN_<SEAT>).
No value is ever printed by issue, rotate or revoke, logged, or written to a config.
Every issue, rotation, revocation and refusal is one Rune.

Env: YMIR_HOST - YMIR_FLEET_REGISTRY - YMIR_MCP_WELL_PORT - YMIR_CARDS_PORT - YMIR_MCP_SKILLS_PORT
     YMIR_MCP_TICKETS_PORT - YMIR_MCP_SNOTRA_PORT - YMIR_HOME_DOOR_PORT - YMIR_A2A_DIRECTORY_PORT - YMIR_PLANE_PORT - YMIR_REGISTRY_PORT
     YMIR_DOOR_WARD_OFFSET (20000) - YMIR_DOOR_FORWARD_PORT (17777)
"""
from __future__ import annotations

import hmac
import json
import os
import queue
import re
import secrets
import select
import shlex
import socket
import subprocess
import sys
import tempfile
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VAULT_FILE = "secrets/doors.env"
KEY_PREFIX = "YMIR_DOOR_TOKEN_"
MAX_HEAD = 64 * 1024
MAX_BODY = 16 * 1024 * 1024
HEAD_TIMEOUT = 15
MAX_CONNECTIONS = 128
TOKEN_NAME = re.compile(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$")


def env_port(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name) or default)
    except ValueError:
        sys.exit(f"door-ward: {name} is not a port number")


def door_ports() -> list[int]:
    """The record doors and the a2a directory, from the same knobs the gateway reads (RULES/07)."""
    return [env_port("YMIR_MCP_WELL_PORT", 8317), env_port("YMIR_CARDS_PORT", 8318),
            env_port("YMIR_MCP_SKILLS_PORT", 8319), env_port("YMIR_MCP_TICKETS_PORT", 8320),
            env_port("YMIR_MCP_SNOTRA_PORT", 8321), env_port("YMIR_HOME_DOOR_PORT", 8324),  # allow-port: ymir/resolve.py's home_door
            directory_port(), env_port("YMIR_REGISTRY_PORT", 11752),  # allow-port: ymir/resolve.py's registry (11752), not the calendar's 8323
            env_port("YMIR_PLANE_PORT", 3897)]  # allow-port: the plane's API (zerwiz/ymir-plane, plan 259 §15.12): a seat's runner


def directory_port() -> int:
    return env_port("YMIR_A2A_DIRECTORY_PORT", 7777)


def ward_port(door: int) -> int:
    return door + env_port("YMIR_DOOR_WARD_OFFSET", 20000)


# ── the seat and the fleet ───────────────────────────────────────────────────

def seat_name() -> str:
    return (os.environ.get("YMIR_HOST") or socket.gethostname().split(".")[0]).lower()


def key_of(seat: str) -> str:
    if not re.match(r"^[a-z0-9][a-z0-9._-]{0,62}$", seat):
        sys.exit("door-ward: a seat name is lowercase letters, digits, '.', '_' or '-'")
    return KEY_PREFIX + re.sub(r"[^A-Z0-9]", "_", seat.upper())


def vault(*args: str, script: str = "hodd.sh", stdin: str | None = None) -> subprocess.CompletedProcess:
    door = ["bash", os.path.join(ROOT, "bin", "vault", script), *args]
    if args[0] not in ("emit", "get"):
        return subprocess.run(door, input=stdin, capture_output=True, text=True, timeout=60)
    # The door prints no value (P-0105): it writes a private file, read back into this process.
    with tempfile.TemporaryDirectory(prefix="door-ward-") as tmp:
        out = os.path.join(tmp, "value")
        done = subprocess.run([*door, "--out", out], input=stdin, capture_output=True, text=True, timeout=60)
        if done.returncode == 0:
            with open(out, encoding="utf-8") as fh:
                done.stdout = fh.read()
    return done


def hoard_dir() -> str:
    out = vault("path").stdout.strip()
    if not out:
        sys.exit("door-ward: the hoard is unresolved (bin/vault/hodd.sh path)")
    return out


def fleet() -> tuple[list[str], str]:
    """(this seat's roles, the heart's tailnet host) from the fleet registry."""
    reg = os.environ.get("YMIR_FLEET_REGISTRY") or os.path.join(hoard_dir(), "data", "fleet.json")
    try:
        with open(reg) as fh:
            doc = json.load(fh)
    except (OSError, ValueError):
        return [], ""
    hosts = doc.get("hosts") or {}
    heart = hosts.get(str(doc.get("heart") or "")) or {}
    addr = str(heart.get("tailnet") or "").split("://")[-1].split(":")[0].split("/")[0]
    return (hosts.get(seat_name()) or {}).get("roles") or [], addr


# ── the Runes ────────────────────────────────────────────────────────────────

def rune(event: str, message: str) -> bool:
    try:
        r = subprocess.run(["bash", os.path.join(ROOT, "bin", "records", "runes-append.sh"),
                            "door-ward", event, "--message", message],
                           capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.SubprocessError):
        return False
    return r.returncode == 0


class RuneWriter:
    """Refusals are written by one thread, so a refused caller never waits on the ledger. The queue
    is bounded; what overflows is counted and written as its own Rune, never dropped in silence."""

    def __init__(self) -> None:
        self.q: queue.Queue = queue.Queue(maxsize=500)
        self.lost = 0
        threading.Thread(target=self._run, daemon=True).start()

    def put(self, event: str, message: str) -> None:
        try:
            self.q.put_nowait((event, message))
        except queue.Full:
            self.lost += 1

    def _run(self) -> None:
        while True:
            event, message = self.q.get()
            if not rune(event, message):
                print(f"door-ward: the Runes ledger refused: {event} {message}", file=sys.stderr, flush=True)
            if self.lost and self.q.empty():
                n, self.lost = self.lost, 0
                rune("door-refused", f"{n} more refusals arrived faster than the ledger could take them")


# ── the tokens ───────────────────────────────────────────────────────────────

def read_tokens() -> dict[str, str]:
    """seat-key -> token, through the vault's own reader. Unreadable means NO token, so every
    request is refused: the ward fails shut."""
    r = vault("emit", VAULT_FILE)
    if r.returncode != 0:
        return {}
    found = {}
    try:
        words = shlex.split(r.stdout)
    except ValueError:
        return {}
    for word in words:
        name, sep, value = word.partition("=")
        if sep and name.startswith(KEY_PREFIX) and len(value) >= 32:
            found[name] = value
    return found


class Tokens:
    """Reloaded whenever the vault file changes, so a rotation needs no restart."""

    def __init__(self) -> None:
        base = os.path.join(hoard_dir(), VAULT_FILE)
        self.paths = (base + ".age", base)
        self.stamp: object = None
        self.held: dict[str, str] = {}
        self.lock = threading.Lock()

    def _stamp(self) -> tuple:
        out = []
        for p in self.paths:
            try:
                s = os.stat(p)
                out.append((s.st_mtime_ns, s.st_size, s.st_ino))
            except OSError:
                out.append(None)
        return tuple(out)

    def seat_of(self, presented: str) -> str:
        """The seat whose token this is, or ''. Every held token is compared, in constant time."""
        with self.lock:
            now = self._stamp()
            if now != self.stamp:
                self.held = read_tokens()
                # an empty read is tried again on the next request rather than remembered
                self.stamp = now if self.held else None
            held = dict(self.held)
        who = ""
        for name, token in held.items():
            if hmac.compare_digest(token.encode(), presented.encode("utf-8", "replace")):
                who = name[len(KEY_PREFIX):].lower()
        return who


def my_token() -> str:
    r = vault("get", VAULT_FILE, key_of(seat_name()))
    token = r.stdout.strip()
    if r.returncode != 0 or not token:
        sys.exit(f"door-ward: no token for seat '{seat_name()}' in {VAULT_FILE} - "
                 f"issue one: bin/ward/door-token.sh issue {seat_name()}")
    return token


# ── the token verbs ──────────────────────────────────────────────────────────

def held_keys() -> list[str]:
    r = vault("names", VAULT_FILE)
    return [n for n in r.stdout.split() if n.startswith(KEY_PREFIX)] if r.returncode == 0 else []


def vault_exists() -> bool:
    base = os.path.join(hoard_dir(), VAULT_FILE)
    return os.path.exists(base) or os.path.exists(base + ".age")


def change_token(verb: str, seat: str) -> int:
    key = key_of(seat)
    existed = vault_exists()
    if existed and vault("names", VAULT_FILE).returncode != 0:
        print(f"door-ward: {VAULT_FILE} cannot be opened on this seat - nothing changed", file=sys.stderr)
        return 1
    has = existed and key in held_keys()
    if verb == "issue" and has:
        print(f"door-ward: {seat} already holds a token - use: rotate {seat}", file=sys.stderr)
        return 1
    if verb in ("rotate", "revoke") and not has:
        print(f"door-ward: {seat} holds no token - use: issue {seat}", file=sys.stderr)
        return 1
    plain = os.path.join(hoard_dir(), VAULT_FILE)
    if not existed:
        os.makedirs(os.path.dirname(plain), mode=0o700, exist_ok=True)
        with open(os.open(plain, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as fh:
            fh.write("# the record doors' tokens, one per seat (bin/ward/door-token.sh)\n")
    try:
        if verb == "revoke":
            r = vault("--del", key, VAULT_FILE, script="hodd-set.sh")
        else:
            r = vault("--stdin", key, VAULT_FILE, script="hodd-set.sh", stdin=secrets.token_urlsafe(32))
    finally:
        # the seed held no secret; the sealed copy is the record from here on
        if not existed and os.path.exists(plain):
            os.remove(plain)
    if r.returncode != 0:
        print(f"door-ward: the vault refused the write: {r.stderr.strip()}", file=sys.stderr)
        return 1
    event = {"issue": "door-token-issued", "rotate": "door-token-rotated", "revoke": "door-token-revoked"}[verb]
    logged = rune(event, f"seat={seat} key={key} by={seat_name()}")
    print(f'door_token[1]{{action,seat,key,rune}}:\n  "{verb}","{seat}","{key}","{"written" if logged else "FAILED"}"')
    return 0 if logged else 1


# ── the HTTP gate ────────────────────────────────────────────────────────────

class Refused(Exception):
    def __init__(self, status: str, why: str) -> None:
        super().__init__(why)
        self.status, self.why = status, why


def read_head(conn: socket.socket) -> tuple[bytes, bytes]:
    data = b""
    while b"\r\n\r\n" not in data:
        if len(data) > MAX_HEAD:
            raise Refused("431 Request Header Fields Too Large", "head too large")
        chunk = conn.recv(4096)
        if not chunk:
            raise ConnectionError("closed before the head ended")
        data += chunk
    head, _, rest = data.partition(b"\r\n\r\n")
    return head, rest


def parse_head(head: bytes) -> tuple[str, str, list[tuple[str, str]]]:
    """Strict on purpose: anything two parsers could read differently is refused."""
    lines = head.decode("latin-1").split("\r\n")
    if any("\r" in ln or "\n" in ln or "\0" in ln for ln in lines):
        raise Refused("400 Bad Request", "bare CR, LF or NUL in the head")
    parts = lines[0].split(" ")
    if len(parts) != 3 or not TOKEN_NAME.match(parts[0]) or parts[2] not in ("HTTP/1.1", "HTTP/1.0"):
        raise Refused("400 Bad Request", "bad request line")
    headers = []
    for line in lines[1:]:
        name, sep, value = line.partition(":")
        if not sep or not TOKEN_NAME.match(name):
            raise Refused("400 Bad Request", "bad header line")
        headers.append((name, value.strip(" \t")))
    return parts[0], parts[1], headers


def values(headers: list[tuple[str, str]], name: str) -> list[str]:
    return [v for n, v in headers if n.lower() == name]


def body_length(headers: list[tuple[str, str]]) -> int:
    if values(headers, "transfer-encoding"):
        raise Refused("411 Length Required", "a chunked request body is not carried")
    lengths = values(headers, "content-length")
    if not lengths:
        return 0
    if len(lengths) != 1 or not re.match(r"^[0-9]{1,10}$", lengths[0]):
        raise Refused("400 Bad Request", "bad content-length")
    if int(lengths[0]) > MAX_BODY:
        raise Refused("413 Content Too Large", "body too large")
    return int(lengths[0])


def answer(conn: socket.socket, status: str, why: str) -> None:
    body = json.dumps({"error": why}).encode()
    extra = 'WWW-Authenticate: Bearer realm="ymir-door"\r\n' if status.startswith("401") else ""
    try:
        conn.sendall(f"HTTP/1.1 {status}\r\n{extra}Content-Type: application/json\r\n"
                     f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode() + body)
        # drain what the caller is still sending, so the close does not reset the answer away
        conn.shutdown(socket.SHUT_WR)
        conn.settimeout(1)
        for _ in range(64):
            if not conn.recv(65536):
                break
    except OSError:
        pass


HOP = {"connection", "keep-alive", "proxy-connection", "proxy-authorization", "upgrade", "expect", "te", "trailer"}


def closing_head(head: bytes) -> tuple[bytes, int | None]:
    """The door's response head, made to say what the ward does: one request, then close. Returns the
    head to send and the body's length, or None when only the door's close ends it."""
    lines = head.split(b"\r\n")
    kept, length, chunked = [lines[0]], None, False
    for line in lines[1:]:
        name, _, value = line.partition(b":")
        name = name.strip().lower()
        if name in (b"connection", b"keep-alive", b"proxy-connection"):
            continue
        if name == b"transfer-encoding":
            chunked = True
        elif name == b"content-length" and value.strip().isdigit():
            length = int(value.strip())
        kept.append(line)
    status = lines[0].split(b" ")[1:2]
    if status in ([b"204"], [b"304"]):
        length, chunked = 0, False
    return b"\r\n".join([*kept, b"Connection: close"]) + b"\r\n\r\n", None if chunked else length


def relay(conn: socket.socket, up: socket.socket) -> None:
    """The door's answer back to the caller. A door may answer `keep-alive` although it was asked to
    close; relayed as it stands, the caller sends its next request down this socket, the ward drops
    it, and the caller reads a reset (the node record doors, 2026-12-12). So the head says `close`."""
    buf, in_head, left = b"", True, None
    while True:
        ready, _, _ = select.select([up, conn], [], [])
        if conn in ready and not conn.recv(65536):
            return                                      # the caller left; drop the stream
        if up not in ready:
            continue
        chunk = up.recv(65536)
        if not chunk:
            if in_head and buf:
                conn.sendall(buf)                       # a cut head is passed on as it came
            return
        if in_head:
            buf += chunk
            while in_head and b"\r\n\r\n" in buf:
                head, _, rest = buf.partition(b"\r\n\r\n")
                if head.split(b" ")[1:2] and head.split(b" ")[1].startswith(b"1"):
                    conn.sendall(head + b"\r\n\r\n")    # an interim answer; the real one follows
                    buf = rest
                    continue
                out, left = closing_head(head)
                conn.sendall(out)
                in_head, chunk, buf = False, rest, b""
            if in_head:
                if len(buf) > MAX_HEAD:
                    return
                continue
        if left is None:
            conn.sendall(chunk)
        else:
            conn.sendall(chunk[:left])
            left -= min(left, len(chunk))
            if not left:
                return


def carry(conn: socket.socket, upstream: tuple[str, int], request_line: str,
          headers: list[tuple[str, str]], length: int, rest: bytes) -> None:
    """Exactly ONE request goes upstream, with `Connection: close`. Bytes the caller sends after
    its body are never forwarded, so a second request cannot ride in on the first one's token."""
    try:
        up = socket.create_connection(upstream, timeout=10)
    except OSError:
        answer(conn, "502 Bad Gateway", "the door behind the ward is not answering")
        return
    with up:
        head = request_line + "".join(f"{n}: {v}\r\n" for n, v in headers) + "Connection: close\r\n\r\n"
        up.sendall(head.encode("latin-1"))
        body, left = rest[:length], length - min(len(rest), length)
        if body:
            up.sendall(body)
        while left:
            chunk = conn.recv(min(left, 65536))
            if not chunk:
                return
            up.sendall(chunk)
            left -= len(chunk)
        up.settimeout(None)
        conn.settimeout(None)
        relay(conn, up)


def ward_one(conn: socket.socket, door: int, tokens: Tokens, runes: RuneWriter) -> None:
    method = path = "?"
    try:
        conn.settimeout(HEAD_TIMEOUT)
        head, rest = read_head(conn)
        method, target, headers = parse_head(head)
        path = re.sub(r"[^A-Za-z0-9/_.-]", "?", target.split("?")[0])[:80]
        auth = values(headers, "authorization")
        if not auth:
            raise Refused("401 Unauthorized", "a bearer token is required")
        scheme, _, presented = auth[0].partition(" ")
        seat = tokens.seat_of(presented.strip()) if len(auth) == 1 and scheme.lower() == "bearer" else ""
        if not seat:
            raise Refused("401 Unauthorized", "the bearer token is not one this door knows")
        length = body_length(headers)
        if any(v.lower() == "100-continue" for v in values(headers, "expect")):
            conn.sendall(b"HTTP/1.1 100 Continue\r\n\r\n")
        # The door learns WHICH seat called (the plane gives a seat only its own work), never the token. A caller's own
        # X-Ymir-Seat is dropped: only the ward may say it.
        kept = [(n, v) for n, v in headers if n.lower() not in HOP and n.lower() not in ("authorization", "x-ymir-seat")]
        kept.append(("X-Ymir-Seat", seat))
        carry(conn, ("127.0.0.1", door), f"{method} {target} HTTP/1.1\r\n", kept, length, rest)
    except Refused as why:
        runes.put("door-refused", f"door={door} status={why.status.split()[0]} {method[:10]} {path}: {why.why}")
        answer(conn, why.status, why.why)
    except (OSError, ConnectionError):
        pass


LOOPBACK_NAMES = {"127.0.0.1", "localhost", "[::1]"}


def forward_one(conn: socket.socket, heart: str, port: int, token: "SeatToken") -> None:
    """The seat's side. A browser page can reach loopback, so a request that carries an Origin, or
    that names any host but loopback (DNS rebinding), never gets this seat's token."""
    try:
        conn.settimeout(HEAD_TIMEOUT)
        head, rest = read_head(conn)
        method, target, headers = parse_head(head)
        host = (values(headers, "host") or [""])[0].rsplit(":", 1)[0].lower()
        if values(headers, "origin") or host not in LOOPBACK_NAMES:
            raise Refused("403 Forbidden", "only a local program may use this forward")
        value = token.get()
        if not value:
            raise Refused("503 Service Unavailable", "this seat holds no door token yet")
        length = body_length(headers)
        if any(v.lower() == "100-continue" for v in values(headers, "expect")):
            conn.sendall(b"HTTP/1.1 100 Continue\r\n\r\n")
        kept = [(n, v) for n, v in headers if n.lower() not in HOP and n.lower() not in ("authorization", "host")]
        kept += [("Host", f"{heart}:{port}"), ("Authorization", f"Bearer {value}")]
        carry(conn, (heart, port), f"{method} {target} HTTP/1.1\r\n", kept, length, rest)
    except Refused as why:
        answer(conn, why.status, why.why)
    except (OSError, ConnectionError):
        pass


class SeatToken:
    TTL = 60

    def __init__(self) -> None:
        self.value, self.until = "", 0.0
        self.lock = threading.Lock()

    def get(self) -> str:
        with self.lock:
            if time.monotonic() >= self.until:
                r = vault("get", VAULT_FILE, key_of(seat_name()))
                self.value = r.stdout.strip() if r.returncode == 0 else ""
                self.until = time.monotonic() + (self.TTL if self.value else 5)
            return self.value


def listen(port: int, handle) -> None:
    """Loopback only, always: `tailscale serve` is what faces the tailnet."""
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port))
    srv.listen(64)
    slots = threading.BoundedSemaphore(MAX_CONNECTIONS)

    def one(conn: socket.socket) -> None:
        try:
            with conn:
                handle(conn)
        finally:
            slots.release()

    def accept() -> None:
        while True:
            conn, _ = srv.accept()
            if not slots.acquire(blocking=False):
                conn.close()
                continue
            threading.Thread(target=one, args=(conn,), daemon=True).start()

    threading.Thread(target=accept, daemon=True).start()


def forever() -> int:
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        return 0


def serve() -> int:
    tokens, runes = Tokens(), RuneWriter()
    for door in door_ports():
        listen(ward_port(door), lambda c, d=door: ward_one(c, d, tokens, runes))
        print(f"door-ward: 127.0.0.1:{ward_port(door)} wards the door on :{door}", flush=True)
    return forever()


def forward() -> int:
    _, heart = fleet()
    if not heart:
        print("door-ward: the fleet registry names no tailnet address for the heart - nothing to forward", flush=True)
        return forever()
    local, port, token = env_port("YMIR_DOOR_FORWARD_PORT", 17777), directory_port(), SeatToken()
    listen(local, lambda c: forward_one(c, heart, port, token))
    print(f"door-ward: 127.0.0.1:{local} forwards to the heart's a2a directory with this seat's token", flush=True)
    return forever()


def check(port: int) -> int:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=3) as s:
            s.sendall(b"GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
            s.settimeout(3)
            return 0 if s.recv(64).split(b" ")[1:2] == [b"401"] else 1
    except OSError:
        return 1


def main(argv: list[str]) -> int:
    verb, rest = (argv[0] if argv else "--help"), argv[1:]
    if verb in ("-h", "--help", "help"):
        print(__doc__)
        return 0
    if verb in ("issue", "rotate", "revoke") and len(rest) == 1:
        return change_token(verb, rest[0])
    if verb == "check" and len(rest) == 1 and rest[0].isdigit():
        return check(int(rest[0]))
    if rest:
        print("door-ward: unknown arguments; see --help", file=sys.stderr)
        return 2
    if verb == "run":
        return serve() if "heart" in fleet()[0] else forward()
    if verb == "serve":
        return serve()
    if verb == "forward":
        return forward()
    if verb == "emit":
        print(my_token())
        return 0
    if verb == "header":
        print("Bearer " + my_token())
        return 0
    if verb == "list":
        for name in held_keys():
            print(name[len(KEY_PREFIX):].lower())
        return 0
    if verb == "ports":
        for door in door_ports():
            print(door, ward_port(door))
        return 0
    print(f"door-ward: unknown command {verb}; see --help", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
