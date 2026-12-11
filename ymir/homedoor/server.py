"""The heart's side: the one clone that commits.

It listens on LOOPBACK only. The fleet reaches it through the token ward (bin/ward/door_ward.py),
which asks every request for a seat's bearer token before it is carried here.

    GET  /health                       the head the heart is on
    GET  /v1/read?path=                one file and its hash
    GET  /v1/bundle?have=<sha>…        the commits a seat's backup is missing
    POST /v1/write   {id,seat,message,files:[{path,base,content}]}   all or nothing; a stale base is 409
    POST /v1/append  {id,seat,path,content}                          adds to a log; never a conflict
    POST /v1/plan    {id,seat,ledger,name,body,row,seed,floor}       takes the next plan number
"""
from __future__ import annotations

import base64
import binascii
import hashlib
import json
import os
import re
import signal
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from ymir.homedoor.common import (ABSENT, LOCK_NAME, DoorError, Repo, is_append_only, locked,
                                  plaintext_secret_path, safe_path, write_atomic)

MAX_BODY = 16 * 1024 * 1024
ID = re.compile(r"^[A-Za-z0-9._:-]{8,200}$")


class Store:
    """Every change to the heart's home goes through here, one at a time."""

    def __init__(self, home: Path, pusher=None):
        self.repo = Repo(home)
        self.home = Path(home)
        self.git_dir = self.repo.git_dir()
        self.applied = self.git_dir / "ymir-home-door"
        self.applied.mkdir(exist_ok=True)
        self.thread_lock = threading.Lock()
        self.pusher = pusher

    # ── reading ──────────────────────────────────────────────────────────────
    def read(self, rel: str) -> dict:
        rel = safe_path(self.home, rel)
        if plaintext_secret_path(rel) or self.repo.ignored(rel):
            raise DoorError(f"{rel} is not served by the door", 403)
        file = self.home / rel
        if not file.is_file():
            return {"path": rel, "hash": ABSENT, "content": "", "head": self.repo.head()}
        data = self.repo.cleaned(rel)
        return {"path": rel, "hash": self.repo.file_hash(rel), "content": base64.b64encode(data).decode(),
                "head": self.repo.head()}

    def bundle(self, haves: list[str]) -> bytes:
        """A git bundle of what the caller lacks; empty when it lacks nothing."""
        known = [h for h in haves if re.fullmatch(r"[0-9a-f]{40,64}", h) and self.repo.has_commit(h)]
        if known and self.repo.out("rev-list", "--count", "HEAD", *("^" + h for h in known)) == "0":
            return b""
        with tempfile.TemporaryDirectory() as tmp:
            file = os.path.join(tmp, "home.bundle")
            self.repo.run("bundle", "create", file, "HEAD", *("^" + h for h in known))
            return Path(file).read_bytes()

    # ── writing ──────────────────────────────────────────────────────────────
    def _record(self, request_id: str) -> Path:
        return self.applied / (hashlib.sha256(request_id.encode()).hexdigest() + ".json")

    def _done_before(self, request_id: str) -> dict | None:
        try:
            return json.loads(self._record(request_id).read_text())
        except (OSError, ValueError):
            pass
        # a crash between the commit and its record: the commit itself carries the id
        found = self.repo.out("log", "-n1", "--format=%H", "--fixed-strings", f"--grep=Door-Id: {request_id}")
        return {"commit": found} if found else None

    def _writable(self, rel: str) -> str:
        rel = safe_path(self.home, rel)
        if plaintext_secret_path(rel):
            raise DoorError(f"{rel}: a secret travels only sealed (.age)", 403)
        if self.repo.ignored(rel):
            raise DoorError(f"{rel} is ignored by the home — nothing new there enters by this door", 403)
        missing = self.repo.unfiltered(rel)
        if missing:
            raise DoorError(f"{rel}: the heart cannot redact it ({missing})", 503)
        return rel

    def _commit(self, changes: dict[str, bytes], message: str, seat: str, request_id: str) -> str:
        """Write and commit exactly these paths; on any failure every file is put back."""
        if self.repo.ok("rev-parse", "-q", "--verify", "MERGE_HEAD"):
            raise DoorError("a merge is open in the heart's home — it must be finished first", 503)
        before = {rel: (self.home / rel).read_bytes() if (self.home / rel).is_file() else None
                  for rel in changes}
        paths = list(changes)
        try:
            for rel, data in changes.items():
                write_atomic(self.home / rel, data)
            for rel in paths:
                self.repo.run("add", *(["-f"] if self.repo.tracked(rel) else []), "--", rel)
            if not self.repo.ok("diff", "--cached", "--quiet", "--", *paths):
                body = f"{message}\n\nDoor-Seat: {seat}\nDoor-Id: {request_id}\n"
                self.repo.run("commit", "-q", "-F", "-", "--", *paths, input=body.encode())
        except BaseException:
            self.repo.run("reset", "-q", "--", *paths, check=False)
            for rel, data in before.items():
                if data is None:
                    (self.home / rel).unlink(missing_ok=True)
                else:
                    write_atomic(self.home / rel, data)
            raise
        return self.repo.head()

    def _once(self, request: dict, act) -> dict:
        """One request is applied once, however often a journal sends it."""
        request_id, seat = str(request.get("id") or ""), str(request.get("seat") or "")
        if not ID.match(request_id):
            raise DoorError("a request needs an id")
        seat = re.sub(r"[^a-z0-9._-]", "", seat.lower())[:63] or "unnamed"
        with self.thread_lock, locked(self.git_dir / LOCK_NAME):
            earlier = self._done_before(request_id)
            if earlier is not None:
                return {**earlier, "repeated": True}
            answer = act(seat, request_id)
            self._record(request_id).write_text(json.dumps(answer))
        if self.pusher:
            self.pusher.wake()
        return answer

    def write(self, request: dict) -> dict:
        def act(seat, request_id):
            files = request.get("files")
            if not isinstance(files, list) or not files:
                raise DoorError("a write names at least one file")
            changes, stale = {}, []
            for row in files:
                rel = self._writable(row.get("path"))
                data = decode(row.get("content"))
                current = self.repo.file_hash(rel)
                if current != row.get("base") and current != self.repo.hash_bytes(rel, data):
                    stale.append({"path": rel, "current": current, "base": row.get("base")})
                changes[rel] = data
            if stale:
                raise DoorError("stale base: the heart's copy changed since it was read: "
                                + ", ".join(s["path"] for s in stale), 409, stale=stale)
            message = str(request.get("message") or "home: a write through the door")[:2000]
            commit = self._commit(changes, message, seat, request_id)
            hashes = {rel: self.repo.file_hash(rel) for rel in changes}
            return {"commit": commit, "hashes": hashes}

        return self._once(request, act)

    def append(self, request: dict) -> dict:
        def act(seat, request_id):
            rel = self._writable(request.get("path"))
            if not is_append_only(self.repo, rel):
                raise DoorError(f"{rel} is not an append-only log — send it as a write with its base", 403)
            data = decode(request.get("content"))
            if not data:
                raise DoorError("nothing to append")
            file = self.home / rel
            old = file.read_bytes() if file.is_file() else b""
            if old and not old.endswith(b"\n"):
                old += b"\n"
            if not data.endswith(b"\n"):
                data += b"\n"
            message = str(request.get("message") or f"log: {seat} appends to {rel}")[:2000]
            return {"commit": self._commit({rel: old + data}, message, seat, request_id)}

        return self._once(request, act)

    def claim_plan(self, request: dict) -> dict:
        """The single writer of plan numbers: the next one is taken and committed in one act."""
        def act(seat, request_id):
            ledger = safe_path(self.home, str(request.get("ledger") or "").rstrip("/"))
            if not ledger.endswith("plans"):
                raise DoorError("a ledger is a plans folder")
            name, body, row = (str(request.get(k) or "") for k in ("name", "body", "row"))
            if "__PAD__" not in name or "/" in name or "__N__" not in body or "__N__" not in row:
                raise DoorError("a plan claim carries name (with __PAD__), body and row (with __N__)")
            directory = self.home / ledger
            taken = [int(m.group()) for f in (directory.iterdir() if directory.is_dir() else [])
                     if (m := re.match(r"\d+", f.name))]
            if self.repo.ok("rev-parse", "-q", "--verify", "origin/main"):
                listed = self.repo.out("ls-tree", "--name-only", "origin/main", ledger + "/")
                taken += [int(m.group()) for line in listed.splitlines()
                          if (m := re.match(r"\d+", line.rsplit("/", 1)[-1]))]
            floor = request.get("floor") if isinstance(request.get("floor"), int) else 0
            number = max(taken + [floor, 0]) + 1
            filename = name.replace("__PAD__", f"{number:03d}")
            rel = self._writable(f"{ledger}/{filename}")
            index = self._writable(f"{ledger}/README.md")

            def fill(text):
                return text.replace("__N__", str(number)).replace("__FILE__", filename)

            old = (self.home / index).read_bytes() if (self.home / index).is_file() \
                else str(request.get("seed") or "# Plans\n\n").encode()
            if old and not old.endswith(b"\n"):
                old += b"\n"
            commit = self._commit({rel: fill(body).encode(), index: old + fill(row).rstrip("\n").encode() + b"\n"},
                                  f"plan {number}: claimed by {seat}", seat, request_id)
            return {"commit": commit, "number": number, "path": rel}

        return self._once(request, act)


def decode(value) -> bytes:
    try:
        return base64.b64decode(str(value or ""), validate=True)
    except (binascii.Error, ValueError) as error:
        raise DoorError("content is not base64") from error


class Pusher:
    """GitHub is the off-site copy. The push runs behind the answer, through home-sync's own road
    (merge, retry, never force), so a slow or absent GitHub never holds a seat's write. It pushes
    commits and stages nothing: a file a process on the heart is still writing stays its own.

    The push itself never holds the home's writer lock (home-sync.sh takes it for local work only),
    so a GitHub that hangs costs nothing but this thread's time."""

    def __init__(self, home: Path, root: Path):
        self.home, self.door = Path(home), root / "bin" / "vault" / "home-sync.sh"
        self.owed, self.event = False, threading.Event()
        self.stopped, self.process = False, None
        self.guard = threading.Lock()
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def wake(self) -> None:
        self.owed = True
        self.event.set()

    def stop(self) -> None:
        """Let the door close: no further push starts, and the one in flight ends with its children."""
        self.stopped = True
        self.event.set()
        with self.guard:
            process = self.process
        if not process or process.poll() is not None:
            return
        if os.name == "posix":
            try:
                os.killpg(process.pid, signal.SIGTERM)     # the push is its own session: git dies with it
            except OSError:
                process.terminate()
        else:
            process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()

    def _run(self) -> None:
        while not self.stopped:
            self.event.wait(timeout=300)      # a push that failed is tried again
            self.event.clear()
            if self.stopped or not self.owed:
                continue
            self.owed = False
            env = {**os.environ, "YMIR_HOME": str(self.home), "YMIR_HOME_DOOR": "0"}
            try:
                with self.guard:
                    if self.stopped:
                        return
                    self.process = subprocess.Popen(
                        ["bash", str(self.door), "push"], env=env, stdout=subprocess.DEVNULL,
                        stderr=subprocess.PIPE, text=True, **({"start_new_session": True} if os.name == "posix" else {}))
                _, said = self.process.communicate(timeout=600)
                failed = (said or "").strip()[-400:] if self.process.returncode else ""
            except (OSError, subprocess.SubprocessError) as error:
                failed = str(error)
            finally:
                with self.guard:
                    self.process = None
            if self.stopped:
                return
            if failed:
                self.owed = True
                print(f"home-door: push failed: {failed}", flush=True)


def handler(store: Store):
    class Handler(BaseHTTPRequestHandler):
        server_version = "ymir-home-door"

        def log_message(self, *args):
            pass

        def _send(self, status: int, payload, kind="application/json"):
            body = payload if isinstance(payload, bytes) else json.dumps(payload).encode()
            try:
                self.send_response(status)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                # the seat stopped waiting (its canary gave up, its command timed out). The write is applied
                # or it is not; either way its journal sends it again, so a hung-up caller is not a fault.
                self.close_connection = True

        def _answer(self, act):
            try:
                # a web page can reach loopback; no program of ours sends an Origin
                if self.headers.get("Origin"):
                    raise DoorError("only a program may use this door", 403)
                act()
            except DoorError as error:
                self._send(error.status, {"error": str(error), **error.extra})
            except Exception as error:  # the caller keeps its write queued on a 500
                print(f"home-door: {type(error).__name__}: {error}", flush=True)
                self._send(500, {"error": f"the door failed: {type(error).__name__}"})

        def do_GET(self):
            url = urlsplit(self.path)
            query = parse_qs(url.query)

            def act():
                if url.path == "/health":
                    self._send(200, {"ok": True, "head": store.repo.head()})
                elif url.path == "/v1/read":
                    self._send(200, store.read((query.get("path") or [""])[0]))
                elif url.path == "/v1/bundle":
                    self._send(200, store.bundle(query.get("have", [])), "application/octet-stream")
                else:
                    raise DoorError("no such verb", 404)

            self._answer(act)

        def do_POST(self):
            def act():
                verbs = {"/v1/write": store.write, "/v1/append": store.append, "/v1/plan": store.claim_plan}
                verb = verbs.get(self.path)
                if not verb:
                    raise DoorError("no such verb", 404)
                length = int(self.headers.get("Content-Length") or 0)
                if not 0 < length <= MAX_BODY:
                    raise DoorError("the body is empty or too large", 413)
                try:
                    request = json.loads(self.rfile.read(length))
                    assert isinstance(request, dict)
                except (ValueError, AssertionError) as error:
                    raise DoorError("the body is not a JSON object") from error
                self._send(200, verb(request))

            self._answer(act)

    return Handler


def make_server(store: Store, port: int) -> ThreadingHTTPServer:
    """Loopback only, always: the ward is what faces the tailnet."""
    ThreadingHTTPServer.allow_reuse_address = True
    return ThreadingHTTPServer(("127.0.0.1", port), handler(store))


def serve(home: Path, root: Path, port: int) -> int:
    subprocess.run(["bash", str(root / "bin" / "vault" / "home-sync.sh"), "setup"],
                   env={**os.environ, "YMIR_HOME": str(home), "YMIR_HOME_DOOR": "0"},
                   capture_output=True, timeout=60)
    store = Store(home, Pusher(home, root))
    server = make_server(store, port)
    print(f"home-door: 127.0.0.1:{port} serves the home", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        store.pusher.stop()      # a push in flight ends with the door, never behind it
    return 0
