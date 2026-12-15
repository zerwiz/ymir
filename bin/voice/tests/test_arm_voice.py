#!/usr/bin/env python3
"""test_arm_voice.py — every arm holder speaks and hears through the one engine, by the voice gate (plan 451 part 6).

Fakes stand in for the house: a Kokoro that records what it was asked, a realtime ear that answers an audio turn with a
transcript, and two gates (the card seat's, and a second seat's that forwards to it). No model, no card, no sound.
  1. SAY      a seat's gate speaks the words as a WAV, in the voice asked for.
  2. CARD     a second seat's say goes to the CARD seat's gate first (the engine says "card").
  3. FALL     with the card seat gone, the same seat speaks from its own engine (the engine says "cpu").
  4. REFUSE   with no engine able to speak, the answer is 503 and says why; empty words are 400.
  5. LEASE    saying keeps the session lease fresh, so the idle watcher never lowers the mouth mid-sentence.
  6. HEAR     a recording streamed through the gate comes back as the ear's words.
  7. DOOR     say.sh writes the WAV and names the seat, voice and engine; hear.sh prints the words.
"""
import asyncio
import importlib.util
import json
import os
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True


def _venv_python() -> str:
    return os.path.join(os.environ.get("YMIR_VOICE_VENV") or os.path.expanduser("~/venvs/s2s"), "bin", "python")


try:
    from websockets.asyncio.server import serve
except ImportError:
    if os.path.exists(_venv_python()) and os.path.realpath(sys.executable) != os.path.realpath(_venv_python()) \
            and not os.environ.get("YMIR_TEST_REEXEC"):
        os.environ["YMIR_TEST_REEXEC"] = "1"
        os.execv(_venv_python(), [_venv_python(), __file__])
    print("skip: no websockets in this python and no voice venv — the gate runs from the engine's venv")
    sys.exit(0)

tmp = tempfile.mkdtemp(prefix="ymir-armvoice-test-")
os.environ["XDG_RUNTIME_DIR"] = tmp
os.environ["YMIR_VOICE_SESSION_LEASE"] = os.path.join(tmp, "lease")
os.environ.pop("YMIR_VOICE_GATE_URL", None)
sys.path.insert(0, os.path.join(HERE, ".."))
import arm_voice  # noqa: E402

spec = importlib.util.spec_from_file_location("voice_gate", os.path.join(HERE, "..", "voice-gate.py"))
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)

passed = failed = 0


def check(label, truth, detail=""):
    global passed, failed
    if truth:
        passed += 1
        print(f"  ok   {label}")
    else:
        failed += 1
        print(f"  FAIL {label} {detail}")


def free_port() -> int:
    import socket
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


asked: list[dict] = []


class Kokoro(BaseHTTPRequestHandler):
    def do_POST(self):  # noqa: N802
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)))
        asked.append(body)
        wav = b"RIFF" + struct.pack("<I", 4) + b"WAVEfake"
        self.send_response(200)
        self.send_header("Content-Length", str(len(wav)))
        self.end_headers()
        self.wfile.write(wav)

    def log_message(self, *a):
        pass


kokoro = ThreadingHTTPServer(("127.0.0.1", 0), Kokoro)
threading.Thread(target=kokoro.serve_forever, daemon=True).start()
os.environ["YMIR_VOICE_KOKORO_URL"] = f"http://127.0.0.1:{kokoro.server_address[1]}"


class Here(gate.Local):
    """A seat's own engine: always able to serve, and its mouth is the fake Kokoro."""

    def __init__(self):
        super().__init__(free_port())

    async def health(self):
        return {"can_serve": True, "up": True, "engine": "cpu", "why": "the engine is up"}


class Nothing(gate.Local):
    async def health(self):
        return {"can_serve": False, "up": False, "engine": "cpu", "why": "the rail holds the card"}


async def ear_handler(ws):
    """A realtime ear: once it has heard enough audio it completes a transcript."""
    await ws.send(json.dumps({"type": "session.created"}))
    heard = 0
    async for raw in ws:
        event = json.loads(raw)
        if event["type"] == "input_audio_buffer.append":
            heard += len(event["audio"])
            if heard > 20000:
                heard = -10**9
                await ws.send(json.dumps({"type": "conversation.item.input_audio_transcription.completed",
                                          "transcript": "  hello   from the card "}))


async def start_gate(choices, port=0, handler_override=None):
    process_request, handler = gate.make_handlers(choices)
    return await serve(handler_override or handler, "127.0.0.1", port, process_request=process_request,
                       select_subprotocol=gate.pick_subprotocol)


def url_of(server) -> str:
    return f"http://127.0.0.1:{server.sockets[0].getsockname()[1]}"


def silent_wav(path: str, seconds: float = 1.0) -> None:
    import wave
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(24000)
        w.writeframes(b"\x01\x00" * int(24000 * seconds))


async def blocking(fn, *a, **k):
    return await asyncio.to_thread(fn, *a, **k)


async def main():
    # the card seat's gate (heimdall), and a second seat's gate in front of it (whynot)
    card = await start_gate([Here()])
    card_port = card.sockets[0].getsockname()[1]
    seat_choices = [gate.Card(card_port), Here()]
    seat = await start_gate(seat_choices)
    seat_url = url_of(seat)

    audio, engine = await blocking(arm_voice.say, "Good evening, Allfather", "bm_george", seat_url)
    check("SAY      the words come back as a WAV", audio[:4] == b"RIFF", repr(audio[:8]))
    check("SAY      in the voice asked for", asked and asked[-1]["voice"] == "bm_george" and asked[-1]["input"] == "Good evening, Allfather"
          and asked[-1]["response_format"] == "wav", str(asked[-1:]))
    check("CARD     the card seat's gate spoke it first", engine == "card", engine)

    lease = os.environ["YMIR_VOICE_SESSION_LEASE"]
    os.utime(lease, (1, 1)) if os.path.exists(lease) else open(lease, "w").close()
    os.utime(lease, (1, 1))
    await blocking(arm_voice.say, "keep the mouth up", "af_heart", seat_url)
    check("LEASE    saying keeps the lease fresh", time.time() - os.path.getmtime(lease) < 30)

    card.close(); await card.wait_closed()
    audio, engine = await blocking(arm_voice.say, "The card is gone", "af_heart", seat_url)
    check("FALL     with the card seat gone, the seat's own engine speaks", audio[:4] == b"RIFF" and engine == "cpu", engine)

    none = await start_gate([Nothing(free_port())])
    try:
        await blocking(arm_voice.say, "anyone?", "af_heart", url_of(none))
        check("REFUSE   no engine able to speak is refused", False, "it spoke")
    except RuntimeError as error:
        check("REFUSE   no engine able to speak is refused, and says why", "rail holds the card" in str(error), str(error))
    try:
        await blocking(urllib.request.urlopen, url_of(none) + "/gate/say?text=", timeout=10)
        check("REFUSE   empty words are 400", False)
    except urllib.error.HTTPError as error:
        check("REFUSE   empty words are 400", error.code == 400, str(error.code))

    # HEAR: a realtime ear behind a gate
    ear = await serve(ear_handler, "127.0.0.1", 0)
    ear_port = ear.sockets[0].getsockname()[1]

    class Ear(Here):
        def __init__(self):
            super().__init__()
            self.port = ear_port

        async def pool(self):
            return {"size": 1, "in_use": 0}

        async def open(self):
            return f"ws://127.0.0.1:{ear_port}"

    heard_gate = await start_gate([Ear()])
    silent = os.path.join(tmp, "note.wav")
    silent_wav(silent, 1.5)
    words = await arm_voice.hear_pcm(arm_voice.pcm24(silent), url_of(heard_gate), wait=20)
    check("HEAR     a recording streamed through the gate comes back as words", words == "hello from the card", words)

    # the doors, as a seat's shell calls them
    env = {**os.environ, "YMIR_VOICE_GATE_URL": url_of(heard_gate), "YMIR_SEAT_NAME": "kvasir"}
    out = os.path.join(tmp, "line.wav")
    done = await blocking(subprocess.run, ["bash", os.path.join(HERE, "..", "say.sh"), "One line for you", "--out", out],
                          capture_output=True, text=True, env=env, timeout=60)
    check("DOOR     say.sh writes the WAV and names seat, voice and engine",
          done.returncode == 0 and os.path.getsize(out) > 8 and '"kvasir"' in done.stdout
          and arm_voice.voice_for("kvasir") in done.stdout, done.stdout + done.stderr)
    done = await blocking(subprocess.run, ["bash", os.path.join(HERE, "..", "hear.sh"), silent],
                          capture_output=True, text=True, env={**env, "YMIR_VOICE_PYTHON": sys.executable}, timeout=60)
    check("DOOR     hear.sh prints the words", done.returncode == 0 and done.stdout.strip() == "hello from the card",
          done.stdout + done.stderr)
    done = await blocking(subprocess.run, ["bash", os.path.join(HERE, "..", "say.sh"), "x"],
                          capture_output=True, text=True, env={**env, "YMIR_VOICE_GATE_URL": "http://127.0.0.1:9"}, timeout=60)
    check("DOOR     a gate that does not answer is exit 1 with the reason", done.returncode == 1 and "does not answer" in done.stderr,
          done.stderr)
    for server in (seat, none, heard_gate, ear):
        server.close()


asyncio.run(main())
kokoro.shutdown()
print(f"{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
