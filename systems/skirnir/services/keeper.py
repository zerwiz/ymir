#!/usr/bin/env python3
"""keeper.py — Skírnir remade in the communication keeper's home (plan 390).

Plan 101 made him a mouth with no hands: every action request was refused. The remake turns it round: *allow by
default, refuse precisely.* Inside a stated autonomy level he reads, drafts and files freely; he sends only through
the outbound guard; what is irreversible or speaks for the operator goes to the operator as a decision.

THE SWITCH is the home itself. Only when `$YMIR_HOME/keepers/communication/autonomy.yaml` exists does the remade
behaviour run; without it plan 101's walls are untouched. `keeper-init.sh` makes the home from `keeper/` here.

    keeper.py classify "<text>"          the class of a request: read | draft | send | irreversible | other
    keeper.py handle "<text>"            what the keeper does with an owner's request (JSON)
    keeper.py guard < text               the outbound guard's verdict on a message (JSON)
    keeper.py alert --kind K "<text>"    one message with what was found and its buttons (JSON)
    keeper.py active                     is the keeper's home switched on

The classes and the level the autonomy file may set for each:
    read          free      answer, summarise, list, show: the ordinary
    draft         free      write a reply or a note into drafts/; nothing leaves
    send          guard     to the operator: free through the guard; to anyone else: a decision
    irreversible  decision  pay, buy, delete, book, move, cancel, invite…: held, with buttons, never done unasked
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import outbound_guard as guard_mod  # noqa: E402

LEVELS = {"read": ("free",), "draft": ("free",), "send": ("free", "guard", "decision"),
          "irreversible": ("decision",)}
DEFAULT_LEVEL = {"read": "free", "draft": "free", "send": "guard", "irreversible": "decision"}

READ = re.compile(r"^(summari[sz]e|show|list|tell|explain|give|what|when|who|where|how|find|check|read|remind me)\b", re.I)
DRAFT = re.compile(r"^(draft|write|compose|reply|respond|prepare)\b", re.I)
SEND_SELF = re.compile(r"^(send|message|email|e-mail|forward|post)\s+(me|myself)\b", re.I)
SEND = re.compile(r"^(send|post|message|email|e-mail|forward|call)\b", re.I)
IRREVERSIBLE = re.compile(r"^(pay|order|buy|delete|cancel|book|schedule|reschedule|move|invite|remove|change|"
                          r"create|set up|add|update)\b", re.I)


def home() -> str:
    return guard_mod.home()


def keeper_home() -> str:
    return os.environ.get("SKIRNIR_KEEPER_HOME") or os.path.join(home(), "keepers", "communication")


def active() -> bool:
    """The remade behaviour runs only in a keeper's home that declares its autonomy."""
    return os.path.isfile(os.path.join(keeper_home(), "autonomy.yaml"))


def autonomy() -> dict:
    """The stated level per class. Unreadable or unknown values fall to the safe default, never to freer."""
    levels = dict(DEFAULT_LEVEL)
    try:
        with open(os.path.join(keeper_home(), "autonomy.yaml"), encoding="utf-8") as fh:
            for line in fh:
                m = re.match(r"^\s*(read|draft|send|irreversible)\s*:\s*([a-z]+)\s*(?:#.*)?$", line)
                if m and m.group(2) in LEVELS[m.group(1)]:
                    levels[m.group(1)] = m.group(2)
    except OSError:
        pass
    return levels


def classify(text: str) -> str:
    t = " ".join((text or "").split())
    if SEND_SELF.match(t):
        return "send"
    if DRAFT.match(t):
        return "draft"
    if SEND.match(t):
        return "send"
    if IRREVERSIBLE.match(t):
        return "irreversible"
    if READ.match(t):
        return "read"
    return "other"


def never_say_path() -> str:
    return os.path.join(keeper_home(), "rules", "never-say.yaml")


def guard(text: str) -> dict:
    """The outbound guard on one message. A list that cannot be read holds everything."""
    try:
        entries = guard_mod.load_list(never_say_path())
        names = guard_mod.machine_names(os.path.join(home(), "hodd", "data", "fleet.json"))
        result = guard_mod.judge(text, entries, names)
    except guard_mod.ListError as exc:
        result = {"verdict": "hold", "text": "", "hits": [{"id": "no-list", "why": str(exc)}], "unjudged": []}
    guard_mod.log_hits(result, os.environ.get("SKIRNIR_GUARD_LOG") or os.path.join(home(), "state", "skirnir-guard.jsonl"))
    return result


def cite(result: dict) -> str:
    return "; ".join(f"{h['id']} ({h['why']})" for h in result["hits"])


def file_item(kind: str, text: str) -> str:
    box = os.path.join(keeper_home(), "drafts")
    os.makedirs(box, exist_ok=True)
    digest = hashlib.sha256(text.encode()).hexdigest()[:6]
    name = f"{time.strftime('%Y%m%dT%H%M%S')}-{kind}-{digest}.md"
    with open(os.path.join(box, name), "w", encoding="utf-8") as fh:
        fh.write(f"# {kind}\n\n{text}\n")
    return name


def decision(text: str, why: str, buttons: list[str]) -> dict:
    return {"action": "held", "answer": f"Held for you, nothing done: {why} Request: {text[:200]}",
            "buttons": buttons, "refused": False}


def handle(text: str) -> dict:
    """What the keeper does with the operator's request. A refusal is never the answer to the ordinary."""
    cls = classify(text)
    if cls == "other":
        return {"action": "pass", "class": cls, "refused": False}
    if cls == "read":
        return {"action": "answer", "class": cls, "refused": False}
    level = autonomy()[cls]
    if cls == "draft":
        name = file_item("draft", text)
        return {"action": "drafted", "class": cls, "refused": False, "file": name,
                "answer": f"Drafted and filed as {name}. Nothing has been sent."}
    verdict = guard(text)
    if verdict["verdict"] == "hold":
        return {**decision(text, f"the outbound guard stopped it: {cite(verdict)}.",
                           ["Send it anyway", "Edit it", "Drop it"]), "class": cls}
    if cls == "send" and level != "decision" and SEND_SELF.match(" ".join(text.split())):
        return {"action": "answer", "class": cls, "refused": False, "text": verdict["text"]}
    why = "it would speak for you or reach someone else." if cls == "send" else "it cannot be undone."
    return {**decision(text, why, ["Go ahead", "Change it", "Drop it"]), "class": cls}


ALERTS = {
    "meeting-cancelled": ("A meeting was cancelled", ["Free the slot", "Ask for a new time", "Leave it"]),
    "meeting-moved": ("A meeting moved", ["Accept the new time", "Propose another", "Leave it"]),
    "mail-needs-you": ("A letter needs you", ["Draft a reply", "Remind me later", "Leave it"]),
    "promo": ("A promotion arrived", ["Learn it for approval", "Ignore it"]),
}


def alert(kind: str, text: str) -> dict:
    """One message with what was found and what each button does, instead of a raw line from the arm."""
    title, buttons = ALERTS.get(kind, ("A notice arrived", ["Look at it", "Leave it"]))
    verdict = guard(text)
    body = verdict["text"] if verdict["verdict"] != "hold" else f"(withheld: {cite(verdict)})"
    return {"message": f"{title}: {body}", "buttons": buttons, "verdict": verdict["verdict"]}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("verb", choices=("classify", "handle", "guard", "alert", "active"))
    ap.add_argument("text", nargs="?")
    ap.add_argument("--kind", default="")
    a = ap.parse_intermixed_args(argv)  # the text may follow --kind (`alert --kind <k> "<text>"`)
    text = a.text if a.text is not None else (sys.stdin.read() if a.verb != "active" else "")
    out = {"classify": lambda: {"class": classify(text)}, "handle": lambda: handle(text),
           "guard": lambda: guard(text), "alert": lambda: alert(a.kind, text),
           "active": lambda: {"active": active()}}[a.verb]()
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
