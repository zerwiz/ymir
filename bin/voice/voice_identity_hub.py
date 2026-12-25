#!/usr/bin/env python3
"""voice_identity_hub.py — the meeting ear for a client that is not the engine: the phone (plan 450, stage 4).

The phone's meeting ear does not keep a list of voices. It sends its audio to the heart, and the heart answers with
labelled turns, from the SAME voice record (voice_identity.Store) and the SAME diarisation rules (meeting_ear.Meeting)
the desktop uses. There is nothing to sync and no phone-local shadow list to go stale: a person forgotten on the heart
is not named by the next phone turn.

The routes live in bin/voice/voice-toolbox.py (loopback only; the phone reaches it through the fleet's own tunnel):

  GET  /identity/people                   who the house knows by voice (names and ids, never a print)
  POST /meeting/start    {title}                          → {id, notice}
  POST /meeting/audio    {id, pcm16_b64, t0?, text?}      → {turns: [...]}   16 kHz mono signed 16-bit little-endian
  GET  /meeting/<id>/transcript
  POST /meeting/tell     {id, line, reply?}               → what to say, and to whom
  POST /meeting/stop     {id}                             → where the record was written

No audio is kept: each request's sound is printed and dropped. The record written on stop holds labels, times and words.
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("voice_identity_hub.py — the meeting ear for a client that is not the engine: the phone (plan 450).")
    raise SystemExit(0)

import base64
import binascii
import secrets
import sys
import threading
import time
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ear_print as ep  # noqa: E402
import meeting_ear as me  # noqa: E402
import voice_identity as vi  # noqa: E402
import voice_tap as tap  # noqa: E402

MAX_PCM_BYTES = 16000 * 2 * 120      # two minutes of sound per request
MAX_MEETINGS = 8
IDLE_S = 3 * 3600


class HubError(Exception):
    def __init__(self, code: int, why: str):
        super().__init__(why)
        self.code, self.why = code, why


class Hub:
    def __init__(self, store: vi.Store | None = None, embedder: ep.Embedder | None = None, save_root=None):
        self.store = store or vi.Store()
        self._embedder = embedder
        self.save_root = save_root
        self.meetings: dict[str, dict] = {}
        self._lock = threading.Lock()

    def embedder(self) -> ep.Embedder:
        if self._embedder is None:
            try:
                self._embedder = ep.default_embedder()
            except (ImportError, FileNotFoundError) as exc:
                raise HubError(503, f"the speaker network is not on this machine: {exc}")
        return self._embedder

    def people(self) -> list[dict]:
        return [{"id": r["id"], "name": r["name"], "source": r["source"]} for r in self.store.list()]

    def start(self, title: str = "meeting") -> dict:
        with self._lock:
            self._reap()
            if len(self.meetings) >= MAX_MEETINGS:
                raise HubError(429, "too many meetings are open on this heart")
            mid = "m-" + secrets.token_hex(6)
            self.meetings[mid] = {"m": me.Meeting(self.store, embedder=self.embedder(), title=str(title)[:80] or "meeting"),
                                  "at": time.time(), "lock": threading.Lock()}
        return {"id": mid, "notice": tap.NOTICE}

    def _get(self, mid: str) -> dict:
        row = self.meetings.get(mid)
        if row is None:
            raise HubError(404, "no such meeting")
        row["at"] = time.time()
        return row

    def audio(self, mid: str, pcm16_b64: str, t0: float | None = None, text: str = "") -> dict:
        row = self._get(mid)
        try:
            raw = base64.b64decode(pcm16_b64 or "", validate=True)
        except (binascii.Error, ValueError):
            raise HubError(400, "pcm16_b64 is not base64")
        if not raw or len(raw) % 2:
            raise HubError(400, "pcm16_b64 must be 16-bit samples")
        if len(raw) > MAX_PCM_BYTES:
            raise HubError(413, "too much sound in one request (two minutes at most)")
        x = np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0
        with row["lock"]:
            turns = row["m"].feed(x, t0=t0)
            if text and len(turns) == 1:
                row["m"].attach_text(turns[0]["n"], text)
                turns[0]["text"] = text.strip()
        return {"turns": turns}

    def transcript(self, mid: str) -> dict:
        m = self._get(mid)["m"]
        return {"text": m.transcript_text(), "spans": m.grouped(), "summary": m.room_summary()}

    def tell(self, mid: str, line: str, reply: str = "") -> dict:
        return self._get(mid)["m"].direct(line, reply=reply)

    def stop(self, mid: str) -> dict:
        with self._lock:
            row = self.meetings.pop(mid, None)
        if row is None:
            raise HubError(404, "no such meeting")
        path = row["m"].save(self.save_root)
        return {"saved": str(path.name)}  # a name, never an address

    def _reap(self) -> None:
        now = time.time()
        for k in [k for k, r in self.meetings.items() if now - r["at"] > IDLE_S]:
            self.meetings.pop(k, None)
