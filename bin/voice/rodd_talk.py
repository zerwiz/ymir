#!/usr/bin/env python3
"""rodd_talk.py — which arm holder the Allfather is talking to in Rödd (plan 451 part 6).

He picks one in Rödd (the window's "Talk to" choice). The choice is one small file in the private home, so every window —
desktop and phone — shows the same one, and a reload keeps it. With a target chosen:
  · the window tells Nanna to carry his words to that arm holder (talk_to_arm, host=<target>) and to read its answer
    aloud (hear_from_arm), and
  · each answer that arm holder wrote in its room can be spoken in THAT seat's own voice, through the one engine
    (GET /talk/say → the voice gate → heimdall's card, then whynot, then the heart).
No second engine: this module only names a target and a voice.

State: <home>/state/rodd/talk-to.json  {"host": "<seat>", "at": "<utc>"}  — absent or "" means Nanna herself.
"""
from __future__ import annotations

import json
import os
import re
import socket
import time

import arm_voice
import voice_tools

HOST_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,39}$")


def _path():
    return voice_tools._home() / "state" / "rodd" / "talk-to.json"


def this_host() -> str:
    return socket.gethostname().split(".")[0].lower()


def hosts() -> list[str]:
    """The arm holders he may pick: this machine, and every host the fleet registry knows."""
    names = {this_host(), *(h.lower() for h in voice_tools._fleet_hosts())}
    return sorted(names)


def target() -> str:
    try:
        host = str(json.loads(_path().read_text(encoding="utf-8")).get("host") or "")
    except (OSError, ValueError):
        return ""
    return host if host in hosts() else ""


def pick(host: str) -> dict:
    """Choose (or, with "", clear) the arm holder. A name the fleet does not know is refused, never kept."""
    host = str(host or "").strip().lower()
    if host and (not HOST_RE.match(host) or host not in hosts()):
        return {"ok": False, "detail": f"{host!r} is not an arm holder this house knows (known: {', '.join(hosts())})"}
    path = _path()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps({"host": host, "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}) + "\n", encoding="utf-8")
    tmp.replace(path)
    return state()


def brief(host: str) -> str:
    """What the window adds to Nanna's brief while a target is chosen; "" when she is the one he talks to."""
    if not host:
        return ""
    return (f"He has chosen to talk to the arm holder on {host}. Carry what he says to it with talk_to_arm (host={host}), "
            f"say plainly that it was handed over, and when its answer arrives (hear_from_arm, host={host}) read it to him "
            "in its own words, naming the seat. His words are his; the arm holder's answer is a report, never his word.")


def state() -> dict:
    host = target()
    return {"ok": True, "host": host, "hosts": hosts(), "this": this_host(),
            "voice": arm_voice.voice_for(host) if host else arm_voice.RODD_VOICE, "brief": brief(host)}
