#!/usr/bin/env python3
"""rodd_wake.py — the wake for Rödd's own seat: a line in any arm's room wakes her window.

The arm holder is woken from its wake queue (gna-pi-watch). Rödd's answers land in each arm's room
(<state>/rodd/room.jsonl) and nothing told her: she read them only when asked. This is her watcher.
It follows the room on every machine (this one, and each fleet host over its ssh road), and keeps one
NOTICE per new line: which machine, who, when — never the words. Her window reads the notices from the
toolbox (GET /wake) and she then reads the room herself with hear_from_arm.

It takes no arm and writes no room. A notice stays until the window acknowledges it (ack), and only the
ack moves the watermark (<home>/state/rodd/wake-seen.json), so a line that lands while the window is
closed is announced when it opens. Card: the toolbox's `/wake` route (bin/voice/voice-toolbox.py).
"""
from __future__ import annotations

import hashlib
import json
import socket
import subprocess
import threading
import time

import voice_tools

ME = socket.gethostname().split(".")[0]
# the remote half: the room is resolved by that machine's own door (never a guessed path), and the tail
# dies with its caller — `cat` ends when stdin closes, so no orphan is left on the other machine
FOLLOW = ('d=${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}; [ -f $d/bin/voice/rodd-room.sh ] || d=$HOME/ymir; '
          'f=$(bash $d/bin/voice/rodd-room.sh path) || exit 3; tail -n 200 -F "$f" & p=$!; cat >/dev/null; kill $p')
RETRY_S = 20.0
IDLE_S = 90.0      # no window has polled for this long: the roads are closed again


def _ssh_argv(user_at: str) -> list[str]:
    import shlex
    return ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3", user_at, "bash -lc " + shlex.quote(FOLLOW)]


def roads() -> dict[str, list[str]]:
    """{machine: the command that follows its room}. This machine first; the fleet registry names the rest."""
    out = {ME: ["bash", "-c", FOLLOW.replace("${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}", str(voice_tools.ROOT))]}
    for name, h in voice_tools._fleet_hosts().items():
        if name != ME:
            out[name] = _ssh_argv(f"{h['user']}@{h['tailnet']}")
    return out


class Watcher:
    def __init__(self, road_map=None, seen_path=None, clock=time.time):
        self._road_map = road_map or roads
        self._seen_path = seen_path or (voice_tools._home() / "state" / "rodd" / "wake-seen.json")
        self._clock = clock
        self._lock = threading.Lock()
        self._events: list[dict] = []
        self._known: set[str] = set()
        self._procs: dict[str, subprocess.Popen] = {}
        self._seq = 0
        self._polled = 0.0
        self._running = False
        try:
            self._seen = json.loads(self._seen_path.read_text())
        except (OSError, ValueError):
            self._seen = {}

    # ── what the window asks ──────────────────────────────────────────────
    def poll(self, ack: int = 0) -> dict:
        """The notices still waiting. `ack` drops every notice up to that number and moves the watermark."""
        with self._lock:
            self._polled = self._clock()
            start, self._running = not self._running, True
            if ack:
                done = [e for e in self._events if e["seq"] <= ack]
                self._events = [e for e in self._events if e["seq"] > ack]
                for e in done:
                    mark = self._seen.get(e["host"]) or {"ts": 0, "keys": []}
                    if e["at"] > mark["ts"]:
                        mark = {"ts": e["at"], "keys": [e["key"]]}
                    elif e["at"] == mark["ts"]:
                        mark["keys"] = mark["keys"] + [e["key"]]
                    self._seen[e["host"]] = mark
                if done:
                    self._keep()
            events = [{k: e[k] for k in ("seq", "host", "from", "at")} for e in self._events]
        if start:
            threading.Thread(target=self._run, daemon=True).start()
        return {"events": events}

    # ── one line from one room ────────────────────────────────────────────
    def take(self, host: str, line: str) -> bool:
        """A room line as it arrives. True when it became a notice."""
        try:
            row = json.loads(line)
            at = int(row["ts"])
        except (ValueError, KeyError, TypeError):
            return False
        sender = str(row.get("from") or "arm")
        if sender in ("Nanna", "Vár") or row.get("to"):        # legacy-id: Nanna in old lines; her own handover lines, and another house's lines
            return False
        key = hashlib.sha256(line.strip().encode()).hexdigest()[:16]
        with self._lock:
            mark = self._seen.get(host)
            if mark is None:                          # first time this room is followed: history stays quiet
                mark = self._seen[host] = {"ts": int(self._clock()) - 60, "keys": []}
                self._keep()
            if at < mark["ts"] or key in mark["keys"] or f"{host}:{key}" in self._known:
                return False
            self._known.add(f"{host}:{key}")
            self._seq = max(self._seq + 1, int(self._clock() * 1000))   # survives a toolbox restart
            self._events.append({"seq": self._seq, "host": host, "from": sender, "at": at, "key": key})
        # where hear_from_arm starts for this machine: at this line, unless an earlier question waits
        table = voice_tools._unheard()
        if self._clock() - table.get(host, 0) > 86400:
            voice_tools._unheard_write({**table, host: at})
        return True

    def _keep(self) -> None:
        try:
            self._seen_path.parent.mkdir(parents=True, exist_ok=True)
            self._seen_path.write_text(json.dumps(self._seen))
        except OSError as exc:
            voice_tools._log("wake.seen_unwritten", error=str(exc)[:200])

    # ── the roads ─────────────────────────────────────────────────────────
    def _run(self) -> None:
        threads: dict[str, threading.Thread] = {}
        while self._clock() - self._polled < IDLE_S:
            for host, argv in self._road_map().items():
                if host not in threads or not threads[host].is_alive():
                    threads[host] = threading.Thread(target=self._follow, args=(host, argv), daemon=True)
                    threads[host].start()
            time.sleep(1.0)
        with self._lock:
            self._running = False
            procs = list(self._procs.values())
        for p in procs:
            p.terminate()

    def _follow(self, host: str, argv: list[str]) -> None:
        try:
            p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, text=True, errors="replace")
        except OSError as exc:
            voice_tools._log("wake.road_failed", host=host, error=str(exc)[:200])
            time.sleep(RETRY_S)
            return
        with self._lock:
            self._procs[host] = p
        for line in p.stdout:
            self.take(host, line)
        p.wait()
        time.sleep(RETRY_S)          # unheld arm or a dropped road: try again, not in a spin
