#!/usr/bin/env python3
"""voice_identity_tools.py — what Vár can DO with voices and a meeting (plan 450, stages 3 and 4).

The logic of the tools lives here as plain functions that return text, so it is testable without the realtime engine.
`voice_tools.py` declares each tool and wraps these in a `ToolResult`.

  voice_identify         who is speaking now (or who was speaking at a named turn)?
  voice_remember_person  bind the voice just heard to a name, with the person's yes (two calls)
  voice_forget_person    revoke a voice profile; the person is refused by name from the next turn
  meeting_listen         start or stop recording the room as a labelled meeting
  meeting_transcript     who said what, in order
  meeting_tell           "Vár, tell Ada …" / "Vár, what did Bram say?"

A voice profile says WHO IS TALKING; the well says WHAT WE KNOW ABOUT THEM. `remember_person` writes both, in two
places, and `forget_person` removes only the first: what the house learned about a person is theirs to ask about
separately. A wrong name is corrected with `voice_remember_person` on the same person id (a rename), and the
conversation stays.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import meeting_ear as me  # noqa: E402
import voice_identity as vi  # noqa: E402
import voice_tap as tap  # noqa: E402


def _slug(name: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", name.lower().strip()).strip("-")
    return (s or "person")[:40]


def _room(live: Path | None = None):
    snap = tap.read_room(live)
    return snap


def _view(store: vi.Store, live: Path | None = None) -> me.Meeting | None:
    snap = _room(live)
    return me.Meeting.from_snapshot(store, snap) if snap else None


# ── voice_identify ──────────────────────────────────────────────────────────────────────────────────────────

def identify(args: dict, store: vi.Store | None = None, live: Path | None = None) -> str:
    store = store or vi.Store()
    if not tap.enabled():
        return "Voice identity is switched off on this seat, so I cannot tell voices apart."
    snap = _room(live)
    if not snap or not snap.get("turns"):
        return ("I have not heard anyone yet on this seat's ear, so I cannot say who is speaking. "
                "If the voice engine is not running or has no speaker network, voices stay anonymous.")
    turns = snap["turns"]
    want = str(args.get("which") or "last").strip()
    t = turns[-1]
    if want.lower() not in ("last", "", "now"):
        label = _view(store, live).label_of(want) or want
        found = [x for x in turns if x["label"].lower() == label.lower()]
        if not found:
            return f"I have not heard anyone called {want} in this room."
        t = found[-1]
    n_turns = sum(1 for x in turns if x["label"] == t["label"])
    if t.get("person_id"):
        return (f"That is {t['label']} (I recognised the voice, score {t.get('confidence', 0):.2f}). "
                f"I have heard them {n_turns} time{'s' if n_turns != 1 else ''} in this room.")
    return (f"I do not know this voice. I am calling it {t['label']} for now (heard {n_turns} time"
            f"{'s' if n_turns != 1 else ''}). I will not guess a name; if someone tells me who it is, and they agree, "
            "I can learn it.")


# ── voice_remember_person ────────────────────────────────────────────────────────────────────────────────────

def remember_person_ask(args: dict, store: vi.Store | None = None, live: Path | None = None) -> tuple[dict | None, str]:
    """Phase one. Returns (the action to remember, the words that ask) or (None, the refusal)."""
    store = store or vi.Store()
    name = str(args.get("name") or "").strip()
    if not name:
        return None, "voice_remember_person needs the person's name."
    prints = tap.read_prints(live)
    clusters = prints.get("clusters", {})
    snap = _room(live) or {}
    cluster = str(args.get("who") or "").strip()
    if not cluster:
        # the last anonymous speaker: the newest turn that carries no name
        anon = [t for t in snap.get("turns", []) if not t.get("person_id") and t.get("cluster") in clusters]
        cluster = anon[-1]["cluster"] if anon else ""
    pid = str(args.get("person_id") or "").strip() or _slug(name)
    existing = store.person(pid)
    if cluster not in clusters:
        if existing and args.get("rename_only"):
            pass
        else:
            return None, ("I have no recent voice to learn: nobody anonymous has spoken lately, or it was too long ago "
                          "(prints are kept only a few minutes). Ask them to say something, then try again.")
    action = {"person_name": name, "person_id": pid, "cluster": cluster, "how": str(args.get("how") or "").strip()[:200],
              "exists": bool(existing)}
    if existing and existing["name"] != name:
        question = (f"{existing['name']} is already known as {pid}. Rename them to {name} and add this voice to theirs? "
                    f"Ask the person: \"May I remember your voice as {name}?\"")
    elif existing:
        question = f"Add this voice to {name}'s profile? Ask them: \"May I keep this voice as part of yours?\""
    else:
        question = (f"Ask the person themselves, out loud: \"May I remember your voice as {name}? I keep a print of "
                    "how you sound, never a recording, and you can ask me to forget it any time.\"")
    return action, question


def remember_person_do(action: dict, store: vi.Store | None = None, live: Path | None = None,
                       observe=None, now: str | None = None) -> str:
    """Phase two, after the person said yes. Writes the profile, the memory, and tells the tap."""
    store = store or vi.Store()
    live = live or tap.live_dir()
    pid, name, cluster = action["person_id"], action["person_name"], action.get("cluster", "")
    prints = (tap.read_prints(live).get("clusters") or {}).get(cluster, [])
    engine = tap.read_prints(live).get("engine", "")
    how = action.get("how") or "introduced by voice in the room"
    existing = store.person(pid)
    consent = f"spoken yes in the room ({(now or vi._now())[:10]})"
    try:
        if existing:
            if existing["name"] != name:
                store.rename(pid, name)
                tap.send_command({"op": "relabel", "person_id": pid, "name": name}, live)
            if prints:
                store.confirm(pid, prints, consent=consent)
        else:
            if not prints:
                return "No voice was kept to learn; nothing was changed."
            store.enrol(pid, name, prints, source="confirmed", engine=engine, consent=consent)
    except (ValueError, PermissionError) as exc:
        return f"Not learned: {exc}."
    if cluster:
        tap.send_command({"op": "bind", "cluster": cluster, "person_id": pid, "name": name}, live)
    note = vi.person_note(name, how, (now or vi._now())[:10])
    well = (observe or _well_observe)(note)
    own = _own_memory(note)
    return (f"Learned: I will know {name} by voice from the next time they speak. "
            f"I kept a note that {name} was introduced ({how}){well}{own}. "
            "Say that in one short sentence, and tell them they can ask me to forget their voice at any time.")


def _well_observe(note: str) -> str:
    door = HERE.parent / "records" / "mimir.sh"
    if not door.is_file():
        return ""
    try:
        r = subprocess.run([str(door), "observe", note, "--source", "voice"], capture_output=True, text=True, timeout=40)
        return " (in the well)" if r.returncode == 0 else " (the well did not answer)"
    except (OSError, subprocess.SubprocessError):
        return " (the well did not answer)"


def _own_memory(note: str) -> str:
    try:
        records = str(HERE.parent / "records")
        if records not in sys.path:
            sys.path.insert(0, records)
        import nanna_memory
        nanna_memory.Store(vi.home_root() / "hodd" / "memory" / "rodd").remember(note, "person", source="voice-identity")
        return " (and in my own memory)"
    except Exception:
        return ""


# ── voice_forget_person ──────────────────────────────────────────────────────────────────────────────────────

def forget_person_ask(args: dict, store: vi.Store | None = None) -> tuple[dict | None, str]:
    store = store or vi.Store()
    who = str(args.get("person") or args.get("name") or args.get("person_id") or "").strip()
    if not who:
        return None, "voice_forget_person needs who to forget."
    row = _find(store, who)
    if not row:
        return None, f"I do not know a voice called {who}; there is nothing to forget."
    return ({"person_id": row["id"], "person_name": row["name"]},
            f"Forget {row['name']}'s voice? From the next time they speak I will not name them. I keep the conversation. "
            "Ask them (or the Allfather) to say yes.")


def _find(store: vi.Store, who: str) -> dict | None:
    want = who.strip().lower()
    rows = store.list()
    for r in rows:
        if r["id"] == want or r["name"].lower() == want:
            return r
    firsts = [r for r in rows if r["name"].split()[0].lower() == want]
    return firsts[0] if len(firsts) == 1 else None


def forget_person_do(action: dict, store: vi.Store | None = None, live: Path | None = None) -> str:
    store = store or vi.Store()
    pid = action["person_id"]
    if not store.forget(pid):
        return "That voice was already gone."
    tap.send_command({"op": "unname", "person_id": pid}, live)
    return (f"Forgotten: I no longer know {action['person_name']} by voice, and their turns in this room are anonymous again. "
            "What the house remembers about them in the well is a separate thing: say so, and offer to look at it.")


# ── the meeting ──────────────────────────────────────────────────────────────────────────────────────────────

def listen(args: dict, live: Path | None = None) -> str:
    live = live or tap.live_dir()
    on = str(args.get("action") or "start").lower() not in ("stop", "off", "end")
    title = str(args.get("title") or "meeting").strip()[:80]
    live.mkdir(parents=True, exist_ok=True)
    tap.write_json(live / "meeting.json", {"on": on, "title": title, "at": time.time()})
    if on:
        return (f"Meeting recording is on ({title}). Say this to the room, in one sentence, before anything else: "
                f"\"{tap.NOTICE}\" I will label who speaks, and keep the words, not the sound.")
    return "Meeting recording is off. The transcript so far is kept in the home."


def transcript(args: dict, store: vi.Store | None = None, live: Path | None = None) -> str:
    m = _view(store or vi.Store(), live)
    if m is None or not m.turns:
        return "Nobody has spoken in the room yet."
    groups = m.grouped()
    last = int(args.get("last") or 12)
    return "\n".join(f"[{me._clock(g['start'])}] {g['label']}: {g['text'] or '…'}" for g in groups[-last:])[:1800]


def tell(args: dict, store: vi.Store | None = None, live: Path | None = None) -> str:
    """The spoken line the model heard, plus (if it has one) the words it wants to say to the person."""
    store = store or vi.Store()
    m = _view(store, live)
    if m is None or not m.turns:
        return "Nobody has spoken in the room yet, so there is nobody to address."
    line = str(args.get("line") or "").strip()
    if not line:
        return "meeting_tell needs the line that was said to me."
    res = m.direct(line, reply=str(args.get("reply") or ""))
    if not res["ok"]:
        return f"I cannot do that: {res['why']}."
    if "answer" in res:
        return res["answer"]
    d = res["delivery"]
    if not d["text"].strip(" ,."):
        ctx = m.context_for(res["directive"]["target"])
        return (f"Who is it for: {d['to']}. You have no words for them yet. Build the reply from THEIR last words only: "
                + json.dumps({"last": [t["text"] for t in ctx["turns"] if t["text"]][-3:],
                              "question": (ctx["question"] or {}).get("text", ""), "room": ctx["room"]})
                + " Then call meeting_tell again with the same line and your reply.")
    live = live or tap.live_dir()
    live.mkdir(parents=True, exist_ok=True)
    with open(live / "outbox.jsonl", "a") as fh:
        fh.write(json.dumps(d) + "\n")
    os.chmod(live / "outbox.jsonl", 0o600)
    if d["mode"] == "private":
        sent = _private_send(d)
        return (f"Private to {d['to']}: held, NOT spoken aloud{sent}. Tell the room only: \"I have a private word for "
                f"{d['to']}.\" Do not say the message itself.")
    return f"Say this aloud to the room, to {d['to']}: {d['text']}"


def _private_send(d: dict) -> str:
    """The operator's own private road, if they configured one: an executable that reads the text on stdin."""
    cmd = os.environ.get("YMIR_VOICE_PRIVATE_SEND", "").strip()
    if not cmd or not Path(cmd).is_file() or not os.access(cmd, os.X_OK):
        return " (kept in the meeting outbox; no private road is configured)"
    try:
        r = subprocess.run([cmd, d.get("person_id") or d["to"]], input=d["text"], capture_output=True, text=True, timeout=30)
        return " (sent by the private road)" if r.returncode == 0 else " (the private road failed; kept in the outbox)"
    except (OSError, subprocess.SubprocessError):
        return " (the private road failed; kept in the outbox)"
