#!/usr/bin/env python3
"""voice_tap.py — the ear's tap: every turn the engine hears is gated, printed, clustered and named (plan 450).

The speech engine runs in its own process; the voice tools run in another (`talk --tool-module voice_tools`). The tap
is how they meet. It sits in the engine's ear (bin/voice/house-engine.py), and after each utterance it writes the
room, a few seconds old, to `$YMIR_HOME/state/voice/live/`:

  room.json      the labelled turns so far (words, times, `Speaker N` or a name), a short summary. No print, no audio.
  prints.json    the last few prints of each ANONYMOUS cluster, so "that is Ada" can be learned. 0600, kept for
                 `PRINT_TTL_S` seconds at most, and wiped when the engine starts.
  commands.jsonl what the tools ask of the tap (bind a cluster to a person, un-name a person); the tap applies and
                 truncates it on the next turn.
  meeting.json   {"on": true, "title": "..."} while a meeting is being recorded to the home.

A failure here never reaches the ear: the engine's own caller wraps every call, and `observe` returns None on any
error. The raw sound is dropped the moment the print is taken.

Usage:
  voice_tap.py status        what the tap holds right now (labels and counts, never a print)
  voice_tap.py wipe          delete the live room and every print in it
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("voice_tap.py — the ear's tap: every turn the engine hears is gated, printed, clustered and named (plan 450).")
    raise SystemExit(0)

import json
import os
import shutil
import sys
import time
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ear_print as ep  # noqa: E402
import meeting_ear as me  # noqa: E402
import voice_identity as vi  # noqa: E402

PRINT_TTL_S = 20 * 60
PRINTS_PER_CLUSTER = 6
KEEP_TURNS = 400
NOTICE = ("Voice identity is on: the house keeps a voice print only of a person who has agreed, never the sound itself, "
          "and anyone can ask to be forgotten.")


def live_dir() -> Path:
    override = os.environ.get("YMIR_VOICE_LIVE_DIR")
    return Path(override).expanduser() if override else vi.home_root() / "state" / "voice" / "live"


def enabled() -> bool:
    return os.environ.get("YMIR_VOICE_IDENTITY", "on").lower() not in ("off", "0", "no")


def write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, separators=(",", ":")))
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def read_json(path: Path, default=None):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return default


def send_command(cmd: dict, live: Path | None = None) -> None:
    """A tool asks the tap for something; the tap does it at the next turn."""
    d = live or live_dir()
    d.mkdir(parents=True, exist_ok=True)
    with open(d / "commands.jsonl", "a") as fh:
        fh.write(json.dumps(cmd, separators=(",", ":")) + "\n")
    os.chmod(d / "commands.jsonl", 0o600)


class LiveTap:
    def __init__(self, live: Path | None = None, store: vi.Store | None = None, embedder: ep.Embedder | None = None):
        self.live = live or live_dir()
        self.store = store or vi.Store()
        self.live.mkdir(parents=True, exist_ok=True)
        os.chmod(self.live, 0o700)
        for stale in self.live.glob("*"):   # a new engine starts with an empty room: no print outlives its engine
            if stale.is_file():
                stale.unlink()
        self.meeting = me.Meeting(self.store, embedder=embedder, title="voice room")
        self.t0 = time.monotonic()
        self.last_turn_n = 0
        self.errors = 0

    # ── one utterance in ──
    def observe(self, audio) -> dict | None:
        try:
            x = np.asarray(audio, dtype=np.float32)
            self._commands()
            began = time.monotonic() - self.t0
            out = self.meeting.feed(x, t0=max(0.0, began - len(x) / ep.SR))
            self._write()
            if out:
                self.last_turn_n = out[-1]["n"]
            return out[-1] if out else None
        except Exception as exc:  # the ear comes first: log and go on
            self.errors += 1
            print(f"voice_tap: {type(exc).__name__}: {exc}", file=sys.stderr)
            return None

    def attach_text(self, text: str) -> None:
        try:
            if self.last_turn_n and text:
                self.meeting.attach_text(self.last_turn_n, text)
                self._write()
        except Exception as exc:
            self.errors += 1
            print(f"voice_tap: {type(exc).__name__}: {exc}", file=sys.stderr)

    # ── what the tools asked ──
    def _commands(self) -> None:
        path = self.live / "commands.jsonl"
        if not path.is_file():
            return
        lines, path_text = [], path.read_text()
        path.unlink(missing_ok=True)
        for raw in path_text.splitlines():
            try:
                lines.append(json.loads(raw))
            except ValueError:
                continue
        for c in lines:
            op = c.get("op")
            if op == "bind":
                self.meeting.bind_cluster(c["cluster"], c["person_id"], c["name"])
            elif op == "unname":
                self.meeting.unname(c["person_id"])
            elif op == "relabel":
                self.meeting.relabel(c["person_id"], c["name"])

    # ── the room, on disk ──
    def _write(self) -> None:
        m = self.meeting
        snap = m.snapshot()
        snap["turns"] = snap["turns"][-KEEP_TURNS:]
        snap["summary"] = m.room_summary()
        snap["notice"] = NOTICE
        snap["at"] = time.time()
        write_json(self.live / "room.json", snap)
        prints = {}
        for cluster, ps in m._prints.items():
            if any(t.cluster == cluster and t.person_id is None for t in m.turns):
                prints[cluster] = [[round(float(v), 4) for v in p] for p in ps[-PRINTS_PER_CLUSTER:]]
        write_json(self.live / "prints.json", {"at": time.time(), "engine": m.embedder.name, "clusters": prints})
        flag = read_json(self.live / "meeting.json", {})
        if flag.get("on"):
            m.title = flag.get("title") or m.title
            m.save()

    def wipe(self) -> None:
        shutil.rmtree(self.live, ignore_errors=True)


# ── readers (the tools' side) ──────────────────────────────────────────────────────────────────────────────────

def read_room(live: Path | None = None) -> dict | None:
    return read_json((live or live_dir()) / "room.json")


def read_prints(live: Path | None = None) -> dict:
    """The recent anonymous prints, or nothing once they are older than their time to live."""
    d = read_json((live or live_dir()) / "prints.json", {}) or {}
    if time.time() - float(d.get("at", 0)) > PRINT_TTL_S:
        return {}
    return d


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "status"
    d = live_dir()
    if cmd == "wipe":
        shutil.rmtree(d, ignore_errors=True)
        print("wiped")
        return 0
    if cmd == "status":
        room = read_room(d)
        prints = read_prints(d)
        print(json.dumps({"dir": str(d), "turns": len((room or {}).get("turns", [])),
                          "anonymous_clusters": sorted(prints.get("clusters", {})), "identity": enabled()}))
        return 0
    print("usage: voice_tap.py status | wipe", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
