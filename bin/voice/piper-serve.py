#!/usr/bin/env python3
# card:
#   id: piper-serve
#   does: serve the fast CPU mouth (Piper) on a loopback port in the shape the voice engine asks for
#   when: CPU voice too slow to its first word; raise the voice with YMIR_VOICE_TTS=piper
#   run: python3 bin/voice/piper-serve.py
#   effect: read, network
#   reason: the engine has no Piper backend, only an OpenAI-compatible one; kokoro-serve speaks Kokoro only
# end card
"""piper-serve.py — Piper behind POST /v1/audio/speech, 24 kHz mono PCM, loopback only (plan 423).

Measured on the fallback's CPU, Kokoro took 2.7 to 3.8 s to its first sound and Piper under 0.3 s.

Env, else ~/.config/ymir/voice.env: YMIR_VOICE_PIPER_PORT (default 22491) · YMIR_VOICE_PIPER_MODEL (a .onnx voice
with its .json beside it; no default, unset is refused). Run it with a python that has piper-tts.
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('piper-serve.py — card: id: piper-serve does: serve the fast CPU mouth (Piper) on a loopback port in the shape the voice engine asks for when: CPU voice too slo…')
    raise SystemExit(0)
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from house_names import say  # noqa: E402
from voice_env import load_machine_env  # noqa: E402

RATE = 24_000


def to_24k(audio: np.ndarray, rate: int) -> bytes:
    """Linear resample of float samples in [-1, 1] to the engine's 24 kHz 16-bit."""
    if rate != RATE and len(audio):
        audio = np.interp(np.arange(0, len(audio), rate / RATE), np.arange(len(audio)), audio)
    return (np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes()


def make_server(port: int, speak) -> ThreadingHTTPServer:
    """speak(text) yields (float samples, sample rate), one sentence at a time."""

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200 if self.path == "/health" else 404)
            self.end_headers()

        def do_POST(self):
            if self.path.rstrip("/") != "/v1/audio/speech":
                self.send_error(404)
                return
            try:
                text = str(json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)))["input"]).strip()
            except (ValueError, KeyError, TypeError):
                self.send_error(400, "want {\"input\": \"...\"}")
                return
            self.send_response(200)
            self.send_header("Content-Type", "audio/pcm")
            self.end_headers()  # HTTP/1.0: the close marks the end, and each sentence goes out as it is made
            try:
                for audio, rate in speak(say(text)) if text else ():
                    self.wfile.write(to_24k(audio, rate))
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass  # the listener barged in

        def log_message(self, *args):
            pass

    return ThreadingHTTPServer(("127.0.0.1", port), Handler)


def main() -> int:
    load_machine_env()
    model = os.path.expanduser(os.environ.get("YMIR_VOICE_PIPER_MODEL") or "")
    if not model:
        print("error: YMIR_VOICE_PIPER_MODEL is unset — name a Piper voice (.onnx) in ~/.config/ymir/voice.env",
              file=sys.stderr)
        return 1
    if not os.path.exists(model):
        print(f"error: no Piper voice at {model} — set YMIR_VOICE_PIPER_MODEL", file=sys.stderr)
        return 1
    from piper import PiperVoice

    voice = PiperVoice.load(model)

    def speak(text):
        for chunk in voice.synthesize(text):
            yield chunk.audio_float_array, chunk.sample_rate

    list(speak("Ready."))  # the first synthesis is the slow one
    port = int(os.environ.get("YMIR_VOICE_PIPER_PORT") or 22491)
    server = make_server(port, speak)
    print(f"piper on 127.0.0.1:{port} voice={os.path.basename(model)}", flush=True)
    server.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
