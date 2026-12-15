#!/usr/bin/env python3
"""test_voice_gate.py — the gate wakes, falls back, lends its seat and says which engine answered (plan 423).

Fake engines stand in for the real one (a pool endpoint and a realtime socket), so nothing is raised, no card is
touched and no unit is started. The claims:

  1. WAKE      a window that connects while the engine is stopped is answered, after the gate raised it.
  2. FALLBACK  when the card seat does not answer, or cannot serve, the local engine answers, and says why.
  3. BACK      the next window goes to the card seat again once it answers.
  4. LEND      a quiet window's seat is given back; speech takes it again, settings and last turns replayed.
  5. HEALTH    asking /v1/pool or /gate/health wakes nothing.
  6. REFUSE    with no engine able to serve, the window is told why.
  7. PIPER     the loopback mouth returns 24 kHz PCM.
  8. SESSION   a lease is beaten while ANY window lives — also while its seat is lent back — and the gate in front
               tells the card seat's gate (GET /gate/keepalive) so the card's idle watchers never lower it under a
               live call; with no window the beat stops (2026-12-15).
"""
import asyncio
import base64
import importlib.util
import json
import os
import struct
import sys
import tempfile
import threading
import time
import urllib.request
from http import HTTPStatus

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True


def _venv_python() -> str:
    venv = os.environ.get("YMIR_VOICE_VENV") or os.path.expanduser("~/venvs/s2s")
    return os.path.join(venv, "bin", "python")


try:
    from websockets.asyncio.client import connect
    from websockets.asyncio.server import serve
except ImportError:
    if os.path.exists(_venv_python()) and os.path.realpath(sys.executable) != os.path.realpath(_venv_python()) \
            and not os.environ.get("YMIR_TEST_REEXEC"):
        os.environ["YMIR_TEST_REEXEC"] = "1"
        os.execv(_venv_python(), [_venv_python(), __file__])
    print("skip: no websockets in this python and no voice venv — the gate runs from the engine's venv")
    sys.exit(0)


def load(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, "..", filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


gate = load("voice_gate", "voice-gate.py")

passed = failed = 0


def check(label: str, truth: bool, detail: str = "") -> None:
    global passed, failed
    if truth:
        passed += 1
        print(f"  ok   {label}")
    else:
        failed += 1
        print(f"  FAIL {label} {detail}")


class FakeEngine:
    """A realtime engine: session.created, then an echo of what it was sent, and a pool."""

    def __init__(self):
        self.server = None
        self.seen: list[list[dict]] = []   # per connection
        self.open = 0

    async def start(self, port: int = 0) -> int:
        def process_request(connection, request):
            if request.headers.get("Upgrade", "").lower() == "websocket":
                return None
            return connection.respond(HTTPStatus.OK, json.dumps({"size": 1, "in_use": self.open}))

        async def handler(ws):
            got: list[dict] = []
            self.seen.append(got)
            self.open += 1
            try:
                await ws.send(json.dumps({"type": "session.created"}))
                async for raw in ws:
                    event = json.loads(raw)
                    got.append(event)
                    if event["type"] == "session.update":
                        await ws.send(json.dumps({"type": "session.updated"}))
                    elif event["type"] == "response.create":
                        await ws.send(json.dumps({"type": "response.created"}))
                        await ws.send(json.dumps({"type": "conversation.item.input_audio_transcription.completed",
                                                  "transcript": "the word is anvil"}))
                        await ws.send(json.dumps({"type": "response.output_audio_transcript.done",
                                                  "transcript": "anvil, noted"}))
                        await ws.send(json.dumps({"type": "response.done", "response": {"output": []}}))
            except Exception:
                pass
            finally:
                self.open -= 1

        self.server = await serve(handler, "127.0.0.1", port, process_request=process_request)
        return self.server.sockets[0].getsockname()[1]

    async def stop(self) -> None:
        if self.server:
            self.server.close()
            await self.server.wait_closed()
            self.server = None


def free_port() -> int:
    import socket
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Local(gate.Local):
    """The gate's local engine, woken by starting the fake instead of running the voice door."""

    def __init__(self, engine: FakeEngine, port: int, allowed: bool = True):
        super().__init__(port)
        self.engine, self.allowed, self.woken = engine, allowed, 0

    async def health(self) -> dict:
        up = await self.pool() is not None
        return {"can_serve": up or self.allowed, "up": up, "engine": "cpu",
                "why": "the engine is up" if up else ("ok" if self.allowed else "the rail holds the card")}

    async def open(self) -> str:
        if await self.pool() is None:
            if not self.allowed:
                raise gate.Refused("the rail holds the card")
            self.woken += 1
            await self.engine.start(self.port)
        return f"ws://127.0.0.1:{self.port}"


async def start_gate(choices: list, port: int = 0):
    process_request, handler = gate.make_handlers(choices)
    server = await serve(handler, "127.0.0.1", port, process_request=process_request,
                         select_subprotocol=gate.pick_subprotocol)
    return server, server.sockets[0].getsockname()[1]


FAKE_SSH = """
import socket, sys, threading
_, port, _, target = sys.argv[sys.argv.index('-L') + 1].split(':')
def pipe(a, b):
    try:
        while data := a.recv(65536):
            b.sendall(data)
    except OSError:
        pass
    b.close()
srv = socket.create_server(('127.0.0.1', int(port)))
while True:
    client, _ = srv.accept()
    far = socket.create_connection(('127.0.0.1', int(target)))
    for pair in ((client, far), (far, client)):
        threading.Thread(target=pipe, args=pair, daemon=True).start()
"""


async def get_json(url: str):
    def fetch():
        try:
            with urllib.request.urlopen(url, timeout=3) as r:
                return r.status, json.load(r)
        except urllib.error.HTTPError as e:
            return e.code, json.load(e)
    return await asyncio.to_thread(fetch)


async def until(ws, kind: str, seen: list | None = None) -> dict:
    while True:
        event = json.loads(await asyncio.wait_for(ws.recv(), 10))
        if seen is not None:
            seen.append(event["type"])
        if event["type"] == kind:
            return event


def audio(level: int) -> str:
    return json.dumps({"type": "input_audio_buffer.append",
                       "audio": base64.b64encode(struct.pack("<h", level) * 480).decode()})


async def main() -> None:
    os.environ["YMIR_VOICE_SESSION_LEASE"] = os.path.join(tempfile.mkdtemp(), "session.lease")   # never this machine's own
    os.environ["YMIR_VOICE_SEAT_QUIET_SECONDS"] = "1"
    os.environ["YMIR_VOICE_CARD_PROBE_SECONDS"] = "1"

    print("wake · health · lend")
    engine = FakeEngine()
    local = Local(engine, free_port())
    server, port = await start_gate([local])
    status, body = await get_json(f"http://127.0.0.1:{port}/v1/pool")
    check("the pool answers free while the engine sleeps", status == 200 and body["size"] > body["in_use"], str(body))
    status, body = await get_json(f"http://127.0.0.1:{port}/gate/health")
    check("health says it can serve", body.get("can_serve") is True and body.get("up") is False, str(body))
    check("asking woke nothing", local.woken == 0)
    async with connect(f"ws://127.0.0.1:{port}/v1/realtime") as ws:
        await ws.send(json.dumps({"type": "session.update", "session": {"instructions": "be brief"}}))
        await until(ws, "session.created")
        told = await until(ws, "ymir.engine")
        check("a connect woke the stopped engine", local.woken == 1)
        check("the window is told which engine answers", told["engine"] == "cpu" and told["fallback"] is False, str(told))
        await until(ws, "session.updated")
        await ws.send(json.dumps({"type": "response.create"}))
        await until(ws, "response.done")
        for _ in range(60):
            if engine.open == 0:
                break
            await asyncio.sleep(0.1)
        check("a quiet window's seat was given back", engine.open == 0)
        for _ in range(5):
            await ws.send(audio(0))
        await asyncio.sleep(0.3)
        check("silence does not take it again", engine.open == 0)
        for _ in range(4):
            await ws.send(audio(4000))
        kinds: list[str] = []
        await until(ws, "ymir.engine", kinds)
        await ws.send(json.dumps({"type": "response.create"}))
        await until(ws, "response.done", kinds)
        check("speech took a seat again", len(engine.seen) == 2)
        check("the window saw no second session.created", "session.created" not in kinds, str(kinds))
        check("the replayed settings were not echoed back", "session.updated" not in kinds, str(kinds))
        replay = engine.seen[1]
        check("the settings were replayed first", replay[0]["type"] == "session.update", str(replay[:1]))
        said = [(e["item"]["role"], e["item"]["content"][0]["text"])
                for e in replay if e["type"] == "conversation.item.create"]
        check("the last turns were replayed", said == [("user", "the word is anvil"), ("assistant", "anvil, noted")], str(said))
        heard = [e for e in replay if e["type"] == "input_audio_buffer.append"]
        check("the first word was not lost", len(heard) >= 4, str(len(heard)))
    async with connect(f"ws://127.0.0.1:{port}/v1/realtime",
                       subprotocols=["realtime", "openai-insecure-api-key.x"]) as ws:
        check("a browser's `realtime` subprotocol is chosen", ws.subprotocol == "realtime", str(ws.subprotocol))
        await until(ws, "session.created")
    server.close()
    await engine.stop()

    print("fallback · back")
    far, near = FakeEngine(), FakeEngine()
    far_local = Local(far, free_port(), allowed=True)
    card_port = free_port()
    near_local = Local(near, free_port())
    server, port = await start_gate([gate.Card(card_port), near_local])

    async def who() -> tuple[dict, dict]:
        async with connect(f"ws://127.0.0.1:{port}/v1/realtime") as ws:
            await until(ws, "session.created")
            return await until(ws, "ymir.engine"), await get_json(f"http://127.0.0.1:{port}/gate/health")

    told, _ = await who()
    check("card seat unreachable: the local engine answers", told.get("fallback") is True and near_local.woken == 1, str(told))
    check("and says why", "does not answer" in told.get("why", ""), str(told))
    far_server, _ = await start_gate([far_local], card_port)
    far_local.kind = "card"
    told, _ = await who()
    check("card seat back: the next window goes to it", told.get("engine") == "card" and far_local.woken == 1
          and not told.get("fallback"), str(told))
    check("the card seat woke its own engine", len(far.seen) == 1)
    await far.stop()
    far_local.allowed = False
    told, (status, body) = await who()
    check("card seat refuses the card: local answers", told.get("fallback") is True and "rail holds" in told.get("why", ""), str(told))
    check("health names the fallback", body.get("fallback") is True, str(body))
    far_server.close()
    server.close()
    await near.stop()

    print("forward")
    seat = FakeEngine()
    seat_server, seat_port = await start_gate([Local(seat, free_port())])
    with tempfile.TemporaryDirectory() as tmp:
        # a stand-in for ssh: it reads -L and pipes that loopback port to the card seat's gate
        fake = os.path.join(tmp, "ssh.py")
        with open(fake, "w") as f:
            f.write(FAKE_SSH)
        os.environ["YMIR_VOICE_SSH"] = f"{sys.executable} {fake}"
        card = gate.Card(free_port(), "cardseat", seat_port)
        state = await card.health()
        check("the gate opens the road to the card seat itself", state.get("can_serve") is True, str(state))
        card.close()
        await asyncio.sleep(0.3)
        state = await card.health()
        check("and opens it again when it has dropped", state.get("can_serve") is True, str(state))
        card.close()
        os.environ.pop("YMIR_VOICE_SSH")
    seat_server.close()
    await seat.stop()

    print("refuse")
    dead = Local(FakeEngine(), free_port(), allowed=False)
    server, port = await start_gate([dead])
    async with connect(f"ws://127.0.0.1:{port}/v1/realtime") as ws:
        event = await until(ws, "error")
        check("the window is told why", "rail holds the card" in event["error"]["message"], str(event))
    status, _ = await get_json(f"http://127.0.0.1:{port}/gate/health")
    check("health says unavailable", status == 503)
    server.close()

    print("session lease · keep-alive")
    lease_dir = tempfile.mkdtemp()
    near_lease, far_lease = os.path.join(lease_dir, "near.lease"), os.path.join(lease_dir, "far.lease")
    os.environ["YMIR_VOICE_SESSION_BEAT"] = "0.2"
    engine = FakeEngine()
    far_gate, far_port = await start_gate([Local(engine, free_port())])        # the card seat's own gate
    card = gate.Card(far_port)                                                  # reached on a port already forwarded
    near_gate, near_port = await start_gate([card, Local(engine, free_port())])
    age = lambda f: (time.time() - os.stat(f).st_mtime) if os.path.exists(f) else 1e9  # noqa: E731
    os.environ["YMIR_VOICE_SESSION_LEASE"] = near_lease
    beating = asyncio.create_task(gate.beat([card]))
    check("no window, no lease", age(near_lease) > 5)
    async with connect(f"ws://127.0.0.1:{near_port}/v1/realtime") as ws:
        await until(ws, "session.created")
        status, body = await get_json(f"http://127.0.0.1:{near_port}/gate/health")
        check("health counts the open window", body.get("windows", 0) >= 1, str(body))   # 2 here: both gates share this process
        for _ in range(60):          # the quiet window gives the seat back; the window stays
            if engine.open == 0:
                break
            await asyncio.sleep(0.1)
        check("the seat is lent back while the window is open", engine.open == 0)
        await asyncio.sleep(1.2)
        check("the window's lease is fresh although the pool says nobody is here", age(near_lease) < 1.0, f"{age(near_lease):.1f}s")
    os.environ["YMIR_VOICE_SESSION_LEASE"] = far_lease
    # the far gate shares this process, so its lease is the same env path: prove the endpoint itself
    os.remove(far_lease) if os.path.exists(far_lease) else None
    status, body = await get_json(f"http://127.0.0.1:{far_port}/gate/keepalive")
    check("GET /gate/keepalive touches the lease and wakes nothing", status == 200 and age(far_lease) < 1.0 and body.get("ok") is True, str(body))
    await asyncio.sleep(0.5)
    os.environ["YMIR_VOICE_SESSION_LEASE"] = near_lease
    before = age(near_lease)
    await asyncio.sleep(1.0)
    check("with the window closed the beat stops", age(near_lease) >= before + 0.8, f"{before:.1f}→{age(near_lease):.1f}")
    beating.cancel()
    near_gate.close()
    far_gate.close()
    await engine.stop()
    print("slot patience")
    # the engine frees a seat a moment after it was given back: taking it again straight away is tried again, not refused
    import types
    session = gate.Session(types.SimpleNamespace(request=types.SimpleNamespace(path="/v1/realtime")), [], False)
    tries = {"n": 0}

    async def busy_then_free(backend):
        tries["n"] += 1
        if tries["n"] < 4:
            raise gate.Refused("All 1 session slots are in use. Disconnect an existing client first.")
        return "upstream", ["events"]

    session._try = busy_then_free
    os.environ["YMIR_VOICE_SLOT_PATIENCE_SECONDS"] = "5"
    got = await session._try_patiently(None)
    check("a seat still held for a moment is tried again", got == ("upstream", ["events"]) and tries["n"] == 4, str(tries))

    async def refused(backend):
        raise gate.Refused("the rail holds the card")

    session._try = refused
    try:
        await session._try_patiently(None)
        check("any other refusal counts at once", False)
    except gate.Refused:
        check("any other refusal counts at once", True)
    os.environ.pop("YMIR_VOICE_SLOT_PATIENCE_SECONDS", None)


    print("piper")
    try:
        import numpy as np
    except ImportError:
        print("  skip: no numpy")
    else:
        piper = load("piper_serve", "piper-serve.py")
        os.environ.pop("YMIR_VOICE_PIPER_MODEL", None)
        check("with no voice named, Piper refuses", piper.main() == 1)
        http = piper.make_server(0, lambda text: [(np.zeros(22050, dtype="float32"), 22050)])
        threading.Thread(target=http.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{http.server_address[1]}/v1/audio/speech"

        def speak():
            with urllib.request.urlopen(urllib.request.Request(url, data=b'{"input": "hello"}'), timeout=5) as r:
                return r.headers["Content-Type"], r.read()

        kind, pcm = await asyncio.to_thread(speak)
        check("one second of audio comes back as 24 kHz PCM", kind == "audio/pcm" and len(pcm) == 48000, f"{kind} {len(pcm)}")
        http.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        os.environ["XDG_CONFIG_HOME"] = tmp  # never this machine's own voice.env
        asyncio.run(main())
    print(f"voice gate: {passed} ok / {failed} fail")
    sys.exit(1 if failed else 0)
