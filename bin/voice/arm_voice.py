#!/usr/bin/env python3
# card:
#   id: arm-voice
#   does: let any arm holder speak to the Allfather and hear a recording through the one voice engine, by the voice gate
#   when: an arm holder (on any seat) must say a line aloud or turn his voice note into words
#   run: bin/voice/say.sh "<words>"   ·   bin/voice/hear.sh <audio file>
#   effect: read, write, network
#   test: bin/voice/tests/test_arm_voice.py
#   reason: plan 451 part 6 — every arm holder uses the one engine; no seat keeps a second one
# end card
"""arm_voice.py — say and hear, for every arm holder (plan 451 part 6).

The voice engine lives once, on the machine with the card (heimdall's GPU), behind the voice gate. A seat that wants to
SPEAK to the Allfather or HEAR a recording asks its own gate (loopback), and the gate picks heimdall's card, then
whynot, then the heart — the same road a Rödd window takes. Nothing here loads a model.

  say   <words> [--voice V] [--out FILE] [--seat NAME] [--room]
        GET <gate>/gate/say  →  a WAV file; prints its path. --room also writes the line into this arm's room
        (bin/voice/rodd-room.sh reply) so Rödd shows it and, when he has picked this arm holder, speaks it in this
        seat's own voice.
  hear  <audio file> [--seat NAME]
        streams the recording over the gate's realtime socket and prints what the ear heard.
  voice <seat>          the Kokoro voice this seat speaks in (stable: the same seat always has the same voice)

Env: YMIR_VOICE_GATE_URL  http base of the gate to ask      (default: loopback, port $YMIR_VOICE_PORT or 8890)
     YMIR_SEAT_VOICE_<SEAT>  a seat's voice, when the default pick is not wanted
Exit: 0 done · 1 the engine could not answer (the reason is on stderr) · 2 usage.
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("arm_voice.py — say and hear for every arm holder, through the one voice engine behind the voice gate.")
    raise SystemExit(0)
import argparse
import asyncio
import base64
import json
import os
import socket
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
import zlib

RODD_VOICE = "af_nicole"
# Kokoro voices a seat may speak in. Rödd's own is not among them: a seat must not sound like her.
SEAT_VOICES = ["bm_george", "am_michael", "bf_emma", "am_adam", "af_heart", "bm_lewis", "af_bella", "am_eric"]
RATE = 24_000
HERE = os.path.dirname(os.path.abspath(__file__))


def seat_name() -> str:
    return (os.environ.get("YMIR_SEAT_NAME") or socket.gethostname().split(".")[0]).lower()


def voice_for(seat: str) -> str:
    """One stable voice per seat: an override, else a pick from the seat's name."""
    seat = (seat or seat_name()).lower()
    key = "YMIR_SEAT_VOICE_" + "".join(c if c.isalnum() else "_" for c in seat).upper()
    if os.environ.get(key):
        return os.environ[key]
    return SEAT_VOICES[zlib.crc32(seat.encode()) % len(SEAT_VOICES)]


def gate_url() -> str:
    return (os.environ.get("YMIR_VOICE_GATE_URL") or "http://" + f"127.0.0.1:{os.environ.get('YMIR_VOICE_PORT') or '8890'}").rstrip("/")


def say(text: str, voice: str, gate: str = "", timeout: float = 120) -> tuple[bytes, str]:
    """The words as a WAV, and which engine spoke. Raises RuntimeError with the gate's own reason."""
    text = " ".join(str(text).split())
    if not text:
        raise RuntimeError("say needs words")
    url = (gate or gate_url()) + "/gate/say?" + urllib.parse.urlencode({"text": text, "voice": voice})
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return r.read(), r.headers.get("X-Ymir-Engine", "")
    except urllib.error.HTTPError as error:
        try:
            why = json.load(error).get("detail", "")
        except ValueError:
            why = ""
        raise RuntimeError(why or f"the gate answered {error.code}")
    except (urllib.error.URLError, OSError) as error:
        raise RuntimeError(f"the voice gate does not answer at {gate or gate_url()}: {error}")


def pcm24(path: str) -> bytes:
    """A recording as 16-bit mono PCM at 24 kHz: a WAV already so is read; anything else goes through ffmpeg."""
    try:
        with wave.open(path, "rb") as w:
            if w.getframerate() == RATE and w.getnchannels() == 1 and w.getsampwidth() == 2:
                return w.readframes(w.getnframes())
    except (wave.Error, EOFError):
        pass
    done = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ar", str(RATE), "-ac", "1", "-f", "s16le", "-"],
                          capture_output=True, timeout=120)
    if done.returncode != 0 or not done.stdout:
        raise RuntimeError("the recording could not be read (needs a 24 kHz mono WAV, or ffmpeg): "
                           + done.stderr.decode(errors="replace")[:160])
    return done.stdout


async def hear_pcm(pcm: bytes, gate: str = "", wait: float = 120) -> str:
    """Stream PCM to the engine through the gate and return the first transcript the ear completes."""
    from websockets.asyncio.client import connect
    base = urllib.parse.urlsplit(gate or gate_url())
    base = urllib.parse.urlunsplit(("wss" if base.scheme == "https" else "ws", base.netloc, base.path.rstrip("/"), "", ""))
    async with connect(base + "/v1/realtime?model=ear", max_size=32 * 1024 * 1024, open_timeout=wait) as ws:
        await ws.send(json.dumps({"type": "session.update", "session": {"type": "realtime", "audio": {"input": {
            "transcription": {"model": "whisper-1"}, "turn_detection": {"type": "server_vad"}}}}}))
        chunk = RATE * 2 // 5   # 200 ms
        padded = pcm + b"\x00" * (RATE * 2 * 2)   # two seconds of quiet closes the turn
        for at in range(0, len(padded), chunk):
            await ws.send(json.dumps({"type": "input_audio_buffer.append",
                                      "audio": base64.b64encode(padded[at:at + chunk]).decode()}))
        deadline = time.monotonic() + wait
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                raise RuntimeError("the ear heard nothing in time")
            event = json.loads(await asyncio.wait_for(ws.recv(), left))
            if event.get("type") == "conversation.item.input_audio_transcription.completed":
                return " ".join(str(event.get("transcript") or "").split())
            if event.get("type") == "error":
                raise RuntimeError((event.get("error") or {}).get("message") or "the engine refused")


def _room(text: str, seat: str) -> str:
    done = subprocess.run(["bash", os.path.join(HERE, "rodd-room.sh"), "reply", text],
                          capture_output=True, text=True, timeout=30, env={**os.environ, "RODD_ROOM_FROM": f"{seat} (arm holder)"})
    return "" if done.returncode == 0 else (done.stderr.strip() or "the room refused the line")


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="arm_voice.py", add_help=False)
    sub = ap.add_subparsers(dest="verb")
    s = sub.add_parser("say"); s.add_argument("words", nargs="+"); s.add_argument("--voice"); s.add_argument("--out")
    s.add_argument("--seat"); s.add_argument("--room", action="store_true")
    h = sub.add_parser("hear"); h.add_argument("audio"); h.add_argument("--seat")
    v = sub.add_parser("voice"); v.add_argument("seat", nargs="?")
    try:
        a = ap.parse_args(argv)
    except SystemExit:
        return 2
    if a.verb == "voice":
        print(voice_for(a.seat or ""))
        return 0
    if a.verb == "say":
        seat = (a.seat or seat_name()).lower()
        words = " ".join(a.words)
        try:
            audio, engine = say(words, a.voice or voice_for(seat))
        except RuntimeError as error:
            print(f"say: {error}", file=sys.stderr)
            return 1
        out = a.out or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", f"ymir-say-{seat}-{int(time.time())}.wav")
        with open(out, "wb") as fh:
            fh.write(audio)
        if a.room:
            why = _room(words, seat)
            if why:
                print(f"say: spoken, but not written to the room: {why}", file=sys.stderr)
        print(f"say[1]{{seat,voice,engine,bytes,file}}:\n  \"{seat}\",\"{a.voice or voice_for(seat)}\",\"{engine}\",{len(audio)},\"{out}\"")
        return 0
    if a.verb == "hear":
        try:
            text = asyncio.run(hear_pcm(pcm24(a.audio)))
        except Exception as error:  # noqa: BLE001 — the reason is the answer
            print(f"hear: {error}", file=sys.stderr)
            return 1
        print(text)
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
