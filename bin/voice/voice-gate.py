#!/usr/bin/env python3
# card:
#   id: voice-gate
#   does: stand in front of the voice engine to wake it on connect, fall back to the CPU and lend its seat
#   when: voice window dead after idle; house voice busy in another window; engine host unreachable
#   run: bin/voice/voice-door.sh gate
#   effect: read, write, network
#   reason: voice-door raises and stops the engine; a long-running socket proxy cannot live in that shell door
# end card
"""voice-gate.py — the one door in front of the voice engine: wake it, fall back, and lend its seat (plan 423).

It listens on the voice port (loopback only) and speaks the engine's own realtime socket, so no client changes:

  WAKE     a window that connects while the engine is stopped is held while the engine is raised, then answered.
  CHOOSE   first another seat's card, reached through a forwarded loopback port (that seat runs a gate too); when
           it cannot serve, this machine's own engine. Decided at every attach, so it switches back by itself.
  LEND     an engine seat is held only while the conversation lives. After a short quiet the gate gives it back
           (another window can speak, the card can idle out) and takes it again when the window speaks, with the
           session's settings and its last turns replayed.

Every attach tells the client which engine answers: {"type": "ymir.engine", "engine": "card"|"cpu", ...}.

Env (all optional):
  YMIR_VOICE_PORT               the port clients use                          (default 8890)
  YMIR_VOICE_ENGINE_PORT        this machine's engine, behind the gate        (unset: no local engine)
  YMIR_VOICE_CARD_PORT          a forwarded port to another seat's gate       (unset: none)
  YMIR_VOICE_CARD_HOST          that seat, as ssh knows it: the gate opens the forward itself when a window
                                asks, so it switches back the moment the seat returns (unset: forwarded elsewhere)
  YMIR_VOICE_SEAT_QUIET_SECONDS quiet before a seat is given back             (default 25; 0 = never)
  YMIR_VOICE_SEAT_WAKE_RMS      loudness that takes a seat back, 16-bit RMS   (default 600)
  YMIR_VOICE_WAKE_SECONDS       how long a cold engine may take               (default 150)
  YMIR_VOICE_CARD_PROBE_SECONDS how long the other seat has to answer         (default 3)
  YMIR_VOICE_WAKE_CMD / _CAN_CMD  raise the local engine / may it be raised   (default: this tree's voice-door.sh)
  YMIR_VOICE_SESSION_LEASE      the file touched while ANY window is connected (default $XDG_RUNTIME_DIR/ymir-voice-session.lease);
                                the idle watchers (voice-idle.sh, kokoro-idle-stop.sh) read it, so an engine is never
                                lowered under a live session even when the gate has lent its seat back
  YMIR_VOICE_SESSION_BEAT       seconds between beats                         (default 10)
  YMIR_VOICE_KOKORO_URL         where this machine's own Kokoro speaks (default: bin/voice/kokoro-lib.sh's one value)
  YMIR_VOICE_KOKORO_WAKE_CMD    raise this machine's own Kokoro when it does not answer
                                (default: systemctl --user start kokoro-serve.service)

SAY (plan 451 part 6): GET /gate/say?text=…&voice=… answers the words as a WAV, spoken by the SAME engine a window
would reach — the card seat's Kokoro first (this gate asks that seat's gate), then this machine's own. Any seat that
runs a gate, or reaches one, speaks to the Allfather through it (bin/voice/say.sh); no seat keeps a second engine.

A live session is the WINDOW, not the engine seat: the gate gives the seat back after a quiet, and the engine's pool
then reads "nobody here" while the window is still open. So the gate beats a lease while a window lives, here and —
through GET /gate/keepalive — on the card seat it forwards to (2026-12-15: the card was idle-stopped under a live call).
"""
# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('voice-gate.py — card: id: voice-gate does: stand in front of the voice engine to wake it on connect, fall back to the CPU and lend its seat when: voice window…')
    raise SystemExit(0)
import array
import asyncio
import base64
import collections
import json
import math
import os
import shlex
import socket
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from http import HTTPStatus

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from websockets.datastructures import Headers
from websockets.exceptions import ConnectionClosed
from websockets.http11 import Response

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from voice_env import load_machine_env  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DOOR = os.path.join(ROOT, "bin", "voice", "voice-door.sh")
GATE_HEADER = "X-Ymir-Gate"
RATE_BYTES = 24_000 * 2  # pcm16 mono at 24 kHz, what the engine's clients send and receive
MAX_BYTES = 32 * 1024 * 1024


def _env(name: str, default: str = "") -> str:
    return os.environ.get(name) or default


WINDOWS: set = set()   # every window connected to this gate, seated or not


def lease_path() -> str:
    run = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return _env("YMIR_VOICE_SESSION_LEASE", os.path.join(run, "ymir-voice-session.lease"))


def touch_lease() -> None:
    """Say a session is live: one file's mtime, read by the idle watchers."""
    path = lease_path()
    try:
        with open(path, "a"):
            pass
        os.utime(path, None)
    except OSError as error:
        log(f"cannot touch the session lease {path}: {error}")


async def beat(choices: list) -> None:
    """While any window lives, keep this seat's lease fresh and tell every card seat we forward to."""
    every = float(_env("YMIR_VOICE_SESSION_BEAT", "10"))
    while True:
        if WINDOWS:
            touch_lease()
            for backend in choices:
                if isinstance(backend, Card):
                    try:
                        await backend.forward()
                        await asyncio.to_thread(http_json, f"http://127.0.0.1:{backend.port}/gate/keepalive", 3)
                    except Exception as error:  # best effort: a card that does not answer has nothing to keep
                        log(f"keep-alive to the card seat failed: {error!r}")
        await asyncio.sleep(every)


def log(text: str) -> None:
    print(f"{time.strftime('%Y-%m-%dT%H:%M:%S%z')} {text}", flush=True)


def http_json(url: str, timeout: float) -> dict | None:
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as error:  # a gate that refuses answers 503 and says why in the body
        try:
            return json.load(error)
        except ValueError:
            return None
    except Exception:
        return None


async def run(cmd: str, timeout: float) -> tuple[int, str]:
    """Run one door verb; return its exit code and its last line, which is where it says why."""
    proc = await asyncio.create_subprocess_exec(
        *shlex.split(cmd), stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
    try:
        out, _ = await asyncio.wait_for(proc.communicate(), timeout)
    except asyncio.TimeoutError:
        proc.kill()
        return 124, "timed out"
    lines = out.decode(errors="replace").strip().splitlines()
    return proc.returncode or 0, lines[-1] if lines else ""


class Refused(Exception):
    """This engine cannot answer now; the message says why."""


class Local:
    """This machine's own engine, raised on demand through the voice door."""

    def __init__(self, port: int):
        self.port = port
        self.wake_cmd = _env("YMIR_VOICE_WAKE_CMD", f"bash {shlex.quote(DOOR)} host")
        self.can_cmd = _env("YMIR_VOICE_CAN_CMD", f"bash {shlex.quote(DOOR)} can-host")
        self.kind = "cpu"
        self._lock = asyncio.Lock()

    async def pool(self) -> dict | None:
        return await asyncio.to_thread(http_json, f"http://127.0.0.1:{self.port}/v1/pool", 2)

    async def health(self) -> dict:
        up = "size" in (await self.pool() or {})
        rc, line = await run(self.can_cmd, 30)
        words = line.split()
        if words[:1] == ["ok"] and len(words) > 1:
            self.kind = words[1]
        if up:
            return {"can_serve": True, "up": True, "engine": self.kind, "why": "the engine is up"}
        return {"can_serve": rc == 0, "up": False, "engine": self.kind, "why": line}

    async def open(self) -> str:
        """Make sure the engine answers; return the socket's base address."""
        async with self._lock:
            state = await self.health()
            if not state["up"]:
                if not state["can_serve"]:
                    raise Refused(state["why"])
                log(f"waking the engine on :{self.port}")
                began = time.monotonic()
                rc, line = await run(self.wake_cmd, float(_env("YMIR_VOICE_WAKE_SECONDS", "150")))
                while "size" not in (await self.pool() or {}):
                    if rc != 0 and rc != 1:
                        raise Refused(line)
                    if time.monotonic() - began > float(_env("YMIR_VOICE_WAKE_SECONDS", "150")):
                        raise Refused(line or "the engine did not come up in time")
                    await asyncio.sleep(1)
                log(f"the engine is up after {time.monotonic() - began:.1f}s")
        return f"ws://127.0.0.1:{self.port}"


class Card:
    """Another seat's gate, reached over a forwarded loopback port. It wakes its own engine."""

    kind = "card"

    def __init__(self, port: int, host: str = "", remote_port: int = 0):
        self.port, self.host, self.remote_port = port, host, remote_port or port
        self._forward = None
        self._lock = asyncio.Lock()

    def _listening(self) -> bool:
        with socket.socket() as s:
            s.settimeout(1)
            return s.connect_ex(("127.0.0.1", self.port)) == 0

    async def forward(self) -> None:
        """Open the loopback road to the card seat, if it is ours to open and is not there."""
        if not self.host:
            return
        async with self._lock:
            if await asyncio.to_thread(self._listening):
                return
            if self._forward is None or self._forward.returncode is not None:
                self._forward = await asyncio.create_subprocess_exec(
                    *shlex.split(_env("YMIR_VOICE_SSH", "ssh")), "-N", "-o", "BatchMode=yes",
                    "-o", "ExitOnForwardFailure=yes", "-o", "ConnectTimeout=3", "-o", "ServerAliveInterval=5",
                    "-o", "ServerAliveCountMax=2", "-L", f"127.0.0.1:{self.port}:127.0.0.1:{self.remote_port}",
                    self.host, stdin=asyncio.subprocess.DEVNULL, stdout=asyncio.subprocess.DEVNULL)
            deadline = time.monotonic() + float(_env("YMIR_VOICE_CARD_PROBE_SECONDS", "3"))
            while self._forward.returncode is None and time.monotonic() < deadline:
                if await asyncio.to_thread(self._listening):
                    return
                await asyncio.sleep(0.1)

    def close(self) -> None:
        if self._forward is not None and self._forward.returncode is None:
            self._forward.kill()

    async def health(self) -> dict:
        await self.forward()
        timeout = float(_env("YMIR_VOICE_CARD_PROBE_SECONDS", "3"))
        state = await asyncio.to_thread(http_json, f"http://127.0.0.1:{self.port}/gate/health", timeout)
        if state and "can_serve" not in state:  # its engine holds the port itself: nothing to wake or lend there
            return {"can_serve": False, "up": False, "engine": self.kind, "why": "the card seat runs no voice gate"}
        return state or {"can_serve": False, "up": False, "engine": self.kind, "why": "the card seat does not answer"}

    async def pool(self) -> dict | None:
        await self.forward()
        return await asyncio.to_thread(http_json, f"http://127.0.0.1:{self.port}/v1/pool", 3)

    async def open(self) -> str:
        state = await self.health()
        if not state.get("can_serve"):
            raise Refused(state.get("why") or "the card seat cannot serve")
        return f"ws://127.0.0.1:{self.port}"


def backends() -> list:
    found = []
    if _env("YMIR_VOICE_CARD_PORT"):
        found.append(Card(int(_env("YMIR_VOICE_CARD_PORT")), _env("YMIR_VOICE_CARD_HOST"),
                          int(_env("YMIR_VOICE_PORT", "8890"))))
    if _env("YMIR_VOICE_ENGINE_PORT"):
        found.append(Local(int(_env("YMIR_VOICE_ENGINE_PORT"))))
    return found


def rms(audio_b64: str) -> float:
    try:
        samples = array.array("h", base64.b64decode(audio_b64))
    except ValueError:
        return 0.0
    if not samples:
        return 0.0
    return math.sqrt(sum(s * s for s in samples) / len(samples))


class Session:
    """One client window: it outlives the engine seats it borrows."""

    PRE_ROLL_SECONDS = 1.0   # kept while the seat is given back, so the first word is not clipped
    HOLD_SECONDS = 30.0      # the most speech held while an engine wakes
    LOUD_CHUNKS = 3          # this many loud chunks of the last ten take the seat back (a click does not)

    def __init__(self, client, choices: list, nested: bool):
        self.client = client
        self.choices = choices
        self.path = client.request.path
        # behind another gate, that gate does the lending: giving the seat back twice would only lose turns
        self.quiet = 0.0 if nested else float(_env("YMIR_VOICE_SEAT_QUIET_SECONDS", "25"))
        self.wake_rms = float(_env("YMIR_VOICE_SEAT_WAKE_RMS", "600"))
        self.upstream = None
        self.backend = None
        self.pump = None
        self.attaching = None
        self.updates: list[str] = []          # session.update messages, in order
        self.history = collections.deque(maxlen=10)   # (role, text)
        self.waiting: list[str] = []          # client messages other than audio, held until attached
        self.audio = collections.deque()      # audio messages held until attached
        self.loud = collections.deque(maxlen=10)
        self.created_sent = False
        self.busy = False                     # a response is being made, or a tool's answer is awaited
        self.last_active = time.monotonic()
        self.playing_until = 0.0
        self.swallow = 0                      # session.updated echoes of replayed settings
        self.lock = asyncio.Lock()            # one writer to the engine at a time, so replay stays in order

    # ── attach and release ──────────────────────────────────────────────────
    async def _try(self, backend):
        base = await backend.open()
        upstream = await connect(f"{base}{self.path}", additional_headers={GATE_HEADER: "1"}, max_size=MAX_BYTES,
                                 open_timeout=float(_env("YMIR_VOICE_WAKE_SECONDS", "150")))
        events = []
        wait = float(_env("YMIR_VOICE_WAKE_SECONDS", "150"))
        try:
            while True:
                event = json.loads(await asyncio.wait_for(upstream.recv(), wait))
                events.append(event)
                if event.get("type") == "session.created":
                    return upstream, events
                if event.get("type") == "error":
                    raise Refused((event.get("error") or {}).get("message") or "the engine refused the session")
        except BaseException:
            await upstream.close()
            raise

    async def _try_patiently(self, backend):
        """The engine frees a seat a moment after the gate gave it back: a window taking its seat again straight away
        met "All 1 session slots are in use" and was closed (2026-12-15, a call dropped after the quiet lending). A refusal
        that says the slot is still held is tried again for a few seconds before it counts."""
        deadline = time.monotonic() + float(_env("YMIR_VOICE_SLOT_PATIENCE_SECONDS", "8"))
        while True:
            try:
                return await self._try(backend)
            except Refused as error:
                if "slots are in use" not in str(error) or time.monotonic() >= deadline:
                    raise
                await asyncio.sleep(0.4)

    async def attach(self) -> None:
        reasons = []
        for backend in self.choices:
            try:
                upstream, events = await self._try_patiently(backend)
            except (Refused, OSError, ConnectionClosed, asyncio.TimeoutError, ValueError) as error:
                reasons.append(f"{backend.kind} :{backend.port}: {error or type(error).__name__}")
                log(f"cannot use the {backend.kind} engine on :{backend.port}: {error or type(error).__name__}")
                continue
            except Exception as error:  # a handshake refused: the next engine may still answer
                reasons.append(f"{backend.kind} :{backend.port}: {type(error).__name__}")
                log(f"cannot use the {backend.kind} engine on :{backend.port}: {error!r}")
                continue
            await self._seated(backend, upstream, events, reasons)
            return
        why = "; ".join(reasons) or "no engine is configured"
        log(f"no engine can answer: {why}")
        await self._tell({"type": "error", "error": {"type": "server_error", "code": "voice_unavailable",
                                                      "message": f"No voice engine can answer: {why}"}})
        await self.client.close(1013, "no voice engine can answer")

    async def _seated(self, backend, upstream, events: list, reasons: list) -> None:
        async with self.lock:
            resumed = self.created_sent
            engine = next((e for e in events if e.get("type") == "ymir.engine"), None)
            if engine is None and isinstance(backend, Local):
                engine = {"type": "ymir.engine", "engine": backend.kind, "fallback": bool(reasons),
                          "why": "; ".join(reasons)}
            if not self.created_sent:
                for event in events:
                    if event.get("type") == "session.created":
                        await self._tell(event)
                self.created_sent = True
            if engine:
                await self._tell(engine)
            # settings first, then what was said, then what the client sent while waiting
            for message in self.updates:
                await upstream.send(message)
            self.swallow = len(self.updates) if resumed else 0
            if resumed:
                for number, (role, text) in enumerate(self.history):
                    part = "input_text" if role == "user" else "output_text"
                    await upstream.send(json.dumps({"type": "conversation.item.create", "item": {
                        "id": f"gate_{number}_{int(time.monotonic() * 1000)}", "type": "message", "role": role,
                        "content": [{"type": part, "text": text}]}}))
            for message in self.waiting:
                await upstream.send(message)
            for message in self.audio:
                await upstream.send(message)
            self.waiting.clear()
            self.audio.clear()
            self.upstream, self.backend = upstream, backend
            self.busy = False
            self.last_active = time.monotonic()
            self.pump = asyncio.create_task(self._from_engine(upstream))
        log(f"{'took a seat back' if resumed else 'seated'} on the {backend.kind} engine (:{backend.port})")

    async def release(self, why: str) -> None:
        async with self.lock:
            upstream, self.upstream = self.upstream, None
            self.busy = False
            self.loud.clear()
        if upstream is None:
            return
        log(f"gave the seat back ({why})")
        if self.pump and self.pump is not asyncio.current_task():
            self.pump.cancel()
        await upstream.close()

    def want_seat(self) -> None:
        if self.upstream is None and (self.attaching is None or self.attaching.done()):
            self.attaching = asyncio.create_task(self.attach())

    # ── the two directions ──────────────────────────────────────────────────
    async def _tell(self, event: dict) -> None:
        try:
            await self.client.send(json.dumps(event))
        except ConnectionClosed:
            pass

    async def _from_engine(self, upstream) -> None:
        try:
            async for raw in upstream:
                try:
                    event = json.loads(raw)
                except ValueError:
                    await self.client.send(raw)
                    continue
                if self._note(event):
                    await self.client.send(raw)
        except ConnectionClosed:
            pass
        # the engine went away by itself (stopped, or the card was taken): keep the window, take a seat on speech
        if self.upstream is upstream:
            await self.release("the engine closed the line")

    def _note(self, event: dict) -> bool:
        """Follow the conversation; return False for an echo of the gate's own replay."""
        kind = event.get("type", "")
        if kind == "session.updated" and self.swallow:
            self.swallow -= 1
            return False
        if kind.startswith("conversation.item.") and str((event.get("item") or {}).get("id", "")).startswith("gate_"):
            return False
        now = time.monotonic()
        if kind != "session.updated":
            self.last_active = now
        if kind == "response.created":
            self.busy = True
        elif kind == "response.done":
            output = (event.get("response") or {}).get("output") or []
            self.busy = any(item.get("type") == "function_call" for item in output)
        elif kind == "response.output_audio.delta":
            seconds = len(event.get("delta") or "") * 3 / 4 / RATE_BYTES
            self.playing_until = max(self.playing_until, now) + seconds
        elif kind == "input_audio_buffer.speech_started":
            self.playing_until = now
        elif kind == "conversation.item.input_audio_transcription.completed" and event.get("transcript"):
            self.history.append(("user", event["transcript"]))
        elif kind == "response.output_audio_transcript.done" and event.get("transcript"):
            self.history.append(("assistant", event["transcript"]))
        return True

    async def _from_client(self, raw) -> None:
        try:
            event = json.loads(raw)
            kind = event.get("type", "")
        except (ValueError, AttributeError):
            kind, event = "", {}
        if kind == "input_audio_buffer.append":
            async with self.lock:
                if self.upstream is not None:
                    await self._send_up(raw)
                    return
                self.audio.append(raw)
                attaching = self.attaching is not None and not self.attaching.done()
                self._trim(self.HOLD_SECONDS if attaching else self.PRE_ROLL_SECONDS)
            self.loud.append(rms(event.get("audio") or "") >= self.wake_rms)
            if not attaching and sum(self.loud) >= self.LOUD_CHUNKS:
                self.loud.clear()
                self.want_seat()
            return
        self.last_active = time.monotonic()
        async with self.lock:
            if kind == "session.update":
                self.updates.append(raw)
                del self.updates[1:-19]   # the first carries the whole setup; keep it and the latest
                if self.upstream is not None:
                    await self._send_up(raw)
                return
            if self.upstream is not None:
                await self._send_up(raw)
                return
            self.waiting.append(raw)
        self.want_seat()

    async def _send_up(self, raw) -> None:
        try:
            await self.upstream.send(raw)
        except ConnectionClosed:
            pass

    def _trim(self, seconds: float) -> None:
        budget = seconds * RATE_BYTES * 4 / 3   # held as base64 inside JSON
        size = sum(len(m) for m in self.audio)
        while self.audio and size > budget:
            size -= len(self.audio.popleft())

    async def _watch_quiet(self) -> None:
        while True:
            await asyncio.sleep(1)
            if not self.quiet or self.upstream is None:
                continue
            idle_since = max(self.last_active, self.playing_until)
            # a tool that never answers must not hold the seat for ever
            limit = max(self.quiet, 120.0) if self.busy else self.quiet
            if time.monotonic() - idle_since >= limit:
                await self.release(f"{int(limit)}s of quiet")

    async def run(self) -> None:
        watch = asyncio.create_task(self._watch_quiet())
        self.want_seat()
        try:
            async for raw in self.client:
                await self._from_client(raw)
        except ConnectionClosed:
            pass
        finally:
            watch.cancel()
            if self.attaching and not self.attaching.done():
                self.attaching.cancel()
            await self.release("the window left")


async def health(choices: list) -> dict:
    """What a connect would get now. Asking wakes nothing."""
    reasons = []
    for backend in choices:
        state = await backend.health()
        if state.get("can_serve"):
            return {**state, "fallback": bool(reasons), "why": "; ".join(reasons) or state.get("why", ""),
                    "windows": len(WINDOWS)}
        reasons.append(f"{backend.kind} :{backend.port}: {state.get('why')}")
    return {"can_serve": False, "up": False, "engine": "none", "why": "; ".join(reasons), "windows": len(WINDOWS)}


async def pool(choices: list) -> dict | None:
    """The engine's own pool shape, so a client that asks before connecting keeps working while it sleeps."""
    for backend in choices:
        state = await backend.health()
        if not state.get("can_serve"):
            continue
        answer = await backend.pool()
        if answer is not None and "size" not in answer:
            answer = None
        if answer is not None and (answer.get("size", 0) > answer.get("in_use", 0) or backend is choices[-1]):
            return answer
        if answer is None:
            return {"size": 1, "in_use": 0, "units": []}
    return None


# ── say: the house's mouth for any seat (plan 451 part 6) ───────────────────────────────────────────────────────
SAY_MAX_CHARS = 2000


def http_bytes(url: str, timeout: float, data: bytes | None = None, headers: dict | None = None) -> bytes:
    request = urllib.request.Request(url, data=data, headers=headers or {})
    with urllib.request.urlopen(request, timeout=timeout) as r:
        return r.read()


def kokoro_speech_url() -> str:
    explicit = _env("YMIR_VOICE_KOKORO_URL")
    if explicit:
        return explicit.rstrip("/") + ("" if explicit.rstrip("/").endswith("/v1/audio/speech") else "/v1/audio/speech")
    import kokoro_url
    return kokoro_url.speech()


def _kokoro_speak(text: str, voice: str, timeout: float) -> bytes:
    body = json.dumps({"model": "kokoro", "voice": voice, "input": text, "response_format": "wav"}).encode()
    return http_bytes(kokoro_speech_url(), timeout, body, {"Content-Type": "application/json"})


async def say_here(text: str, voice: str) -> bytes:
    """This machine's own Kokoro: raised when it sleeps (the idle watcher lowers it), then asked once more."""
    wait = float(_env("YMIR_VOICE_WAKE_SECONDS", "150"))
    try:
        return await asyncio.to_thread(_kokoro_speak, text, voice, 60)
    except (urllib.error.URLError, OSError, ConnectionError):
        pass
    code, line = await run(_env("YMIR_VOICE_KOKORO_WAKE_CMD", "systemctl --user start kokoro-serve.service"), 60)
    if code not in (0, 1):
        raise Refused(f"the mouth could not be raised: {line}")
    began = time.monotonic()
    while True:
        try:
            return await asyncio.to_thread(_kokoro_speak, text, voice, 60)
        except (urllib.error.URLError, OSError, ConnectionError) as error:
            if time.monotonic() - began > min(wait, 90):
                raise Refused(f"the mouth did not come up: {error}")
            await asyncio.sleep(1)


async def say(choices: list, text: str, voice: str) -> tuple[bytes, str]:
    """Speak through the first seat that can. Returns (WAV bytes, which engine spoke). Raises Refused with every why."""
    reasons = []
    query = urllib.parse.urlencode({"text": text, "voice": voice})
    for backend in choices:
        state = await backend.health()
        if not state.get("can_serve"):
            reasons.append(f"{backend.kind} :{backend.port}: {state.get('why')}")
            continue
        try:
            if isinstance(backend, Card):
                audio = await asyncio.to_thread(http_bytes, f"http://127.0.0.1:{backend.port}/gate/say?{query}", 90)
            else:
                audio = await say_here(text, voice)
        except (Refused, urllib.error.URLError, OSError, ConnectionError, ValueError) as error:
            reasons.append(f"{backend.kind} :{backend.port}: {error or type(error).__name__}")
            continue
        return audio, backend.kind
    raise Refused("; ".join(reasons) or "no engine is configured")


def pick_subprotocol(connection, offered):
    """A browser offers `realtime` and drops the line unless it is chosen; other clients offer nothing."""
    return "realtime" if "realtime" in offered else None


def make_handlers(choices: list):
    async def process_request(connection, request):
        if request.headers.get("Upgrade", "").lower() == "websocket":
            return None
        path = request.path.split("?")[0]
        if path == "/gate/keepalive":   # a gate in front of us says its window lives: nothing is woken, one file is touched
            touch_lease()
            response = connection.respond(HTTPStatus.OK, json.dumps({"ok": True, "windows": len(WINDOWS)}) + "\n")
            del response.headers["Content-Type"]
            response.headers["Content-Type"] = "application/json"
            return response
        if path == "/gate/say":   # the house's mouth: the words come back as one WAV (plan 451 part 6)
            query = urllib.parse.parse_qs(request.path.partition("?")[2])
            text = " ".join((query.get("text") or [""])[0].split())[:SAY_MAX_CHARS]
            voice = (query.get("voice") or ["af_nicole"])[0][:40]
            if not text:
                return connection.respond(HTTPStatus.BAD_REQUEST, json.dumps({"detail": "say needs text"}) + "\n")
            touch_lease()   # the mouth is in use: its idle watcher must not lower it mid-sentence
            try:
                audio, engine = await say(choices, text, voice)
            except Refused as error:
                response = connection.respond(HTTPStatus.SERVICE_UNAVAILABLE, json.dumps({"detail": str(error)}) + "\n")
                del response.headers["Content-Type"]
                response.headers["Content-Type"] = "application/json"
                return response
            log(f"said {len(text)} characters in {voice} on the {engine} engine")
            return Response(200, "OK", Headers([("Content-Type", "audio/wav"), ("Content-Length", str(len(audio))),
                                                 ("X-Ymir-Engine", engine)]), audio)
        if path == "/v1/pool":
            body = await pool(choices)
        else:
            body = await health(choices)
        ok = body is not None and (path == "/v1/pool" or body.get("can_serve"))
        response = connection.respond(HTTPStatus.OK if ok else HTTPStatus.SERVICE_UNAVAILABLE,
                                      json.dumps(body or {"detail": "no voice engine can answer"}) + "\n")
        del response.headers["Content-Type"]
        response.headers["Content-Type"] = "application/json"
        return response

    async def handler(client):
        nested = bool(client.request.headers.get(GATE_HEADER))
        WINDOWS.add(client)
        touch_lease()
        try:
            await Session(client, choices, nested).run()
        finally:
            WINDOWS.discard(client)

    return process_request, handler


async def main() -> int:
    load_machine_env()
    port = int(_env("YMIR_VOICE_PORT", "8890"))
    choices = backends()
    if not choices:
        print("error: no engine behind the gate — set YMIR_VOICE_ENGINE_PORT and/or YMIR_VOICE_CARD_PORT", file=sys.stderr)
        return 2
    if any(b.port == port for b in choices):
        print(f"error: an engine port equals the gate's own port {port}", file=sys.stderr)
        return 2
    process_request, handler = make_handlers(choices)
    beating = asyncio.create_task(beat(choices))
    async with serve(handler, "127.0.0.1", port, process_request=process_request, max_size=MAX_BYTES,
                     select_subprotocol=pick_subprotocol):
        log(f"gate on 127.0.0.1:{port} → " + " then ".join(f"{b.kind}:{b.port}" for b in choices))
        await asyncio.get_running_loop().create_future()
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
