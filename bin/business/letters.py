#!/usr/bin/env python3
"""letters.py — a desk draft becomes a letter only after the operator's yes, through the letters gate.

The model writes a draft file. This code, which the model cannot call, puts it in the operator's Gmail drafts
(`mail-send.sh draft`), shows the operator the exact letter with two buttons, and on a yes binds the word to
those bytes (`snotra-approve.sh approve`) and sends (`mail-send.sh send`). Nothing here talks to Gmail itself.

`letters.mode` in config/business.yaml: `off` (default — nothing is written to Gmail) or `ask`.
"""
from __future__ import annotations

import contextlib
import email
import email.policy
import fcntl
import hashlib
import json
import os
import re
import subprocess
import time
from pathlib import Path

import desk

DRAFT_ID = re.compile(r"[A-Za-z0-9_-]{1,64}")


def mode(cfg: dict) -> str:
    # YAML reads a bare `off` as False
    return "ask" if str((cfg.get("letters") or {}).get("mode") or "off").lower() == "ask" else "off"


def labels(cfg: dict) -> tuple[str, str]:
    row = (cfg.get("letters") or {}).get("labels") or {}
    return str(row.get("yes") or "Send"), str(row.get("no") or "Do not send")


def door(env_name: str, relative: str) -> str:
    return os.environ.get(env_name) or str(desk.CODE_ROOT / relative)


def gate(*args: str) -> subprocess.CompletedProcess:
    path = door("YMIR_MAIL_SEND", "systems/snotra/services/letters/mail-send.sh")
    return subprocess.run(["bash", path, *args], capture_output=True, text=True, timeout=180)


def approve(*args: str) -> subprocess.CompletedProcess:
    path = door("YMIR_MAIL_APPROVE", "systems/snotra/services/approve/snotra-approve.sh")
    return subprocess.run(["bash", path, *args], capture_output=True, text=True, timeout=180)


def why(proc: subprocess.CompletedProcess) -> str:
    lines = [l for l in (proc.stderr or proc.stdout).strip().splitlines() if l.strip()]
    return (lines[-1] if lines else f"exit {proc.returncode}")[:300]


def shelf(cfg: dict) -> Path:
    path = desk.place(cfg) / "letters"
    path.mkdir(parents=True, exist_ok=True)
    path.chmod(0o700)
    return path


@contextlib.contextmanager
def lock(cfg: dict):
    with open(shelf(cfg) / ".lock", "w") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        yield


def save(cfg: dict, record: dict) -> None:
    desk.write_private(shelf(cfg) / f"{record['name']}.json", json.dumps(record, ensure_ascii=False, indent=1))


def records(cfg: dict) -> list[dict]:
    return [json.loads(p.read_text(encoding="utf-8")) for p in sorted(shelf(cfg).glob("*.json"))]


def parse_draft(text: str) -> tuple[dict, str]:
    head, _, body = text.partition("\n\n")
    fields = dict(line.split(": ", 1) for line in head.splitlines() if ": " in line)
    return fields, body


def answered_id(cfg: dict, ident: str) -> str:
    """The Gmail id of the mail a draft answers — only one this desk was really handed."""
    if not ident:
        return ""
    path = desk.place(cfg) / "inbox" / f"{desk.safe_id(ident)}.json"
    try:
        found = str(json.loads(path.read_text(encoding="utf-8")).get("id") or "")
    except (OSError, ValueError):
        return ""
    return found if DRAFT_ID.fullmatch(found) else ""


def live_bytes(draft_id: str) -> str:
    out = gate("raw", draft_id)
    if out.returncode != 0:
        raise desk.Refused(f"the draft cannot be read back from Gmail: {why(out)}")
    return out.stdout.rstrip("\n")  # as snotra-approve.sh hashes it


def digest(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def letter_text(raw: str) -> str:
    """What leaves, read from the bytes that leave: every recipient header, the subject, the words."""
    msg = email.message_from_string(raw, policy=email.policy.default)
    head = [f"{name}: {msg[name]}" for name in ("To", "Cc", "Bcc", "Subject") if msg[name]]
    part = msg.get_body(preferencelist=("plain",))
    attached = [p.get_filename() for p in msg.iter_attachments() if p.get_filename()]
    if attached:
        head.append("Attachments: " + ", ".join(attached))
    return "\n".join(head) + "\n\n" + (part.get_content() if part else "(no plain text — read it in Gmail)")


def show(cfg: dict, record: dict) -> None:
    """Send the exact letter to the operator with its two buttons."""
    raw = live_bytes(record["draft_id"])
    record["sha"] = digest(raw)
    record["ref"] = hashlib.sha256(f"{record['draft_id']}:{record['sha']}".encode()).hexdigest()[:24]
    record["text"] = letter_text(raw)
    record["status"] = "unshown"
    save(cfg, record)
    yes, no = labels(cfg)
    markup = {"inline_keyboard": [[{"text": f"✉️ {yes}", "callback_data": f"desk:y:{record['ref']}"},
                                   {"text": f"✋ {no}", "callback_data": f"desk:n:{record['ref']}"}]]}
    desk.telegram_send(desk.bot_token(cfg), desk.operator_id(),
                       "A letter waits for your word. Nothing is sent yet.\n\n" + record["text"], markup)
    record["status"] = "offered"
    save(cfg, record)


def make(cfg: dict, path: Path) -> dict:
    fields, body = parse_draft(path.read_text(encoding="utf-8"))
    body_file = shelf(cfg) / f"{path.stem}.body"
    desk.write_private(body_file, body)
    args = ["draft", "--to", fields.get("To", ""), "--subject", fields.get("Subject", ""), "--body", str(body_file)]
    reply = answered_id(cfg, fields.get("Reply-To-Id", ""))
    if reply:
        args += ["--reply-to", reply]
    out = gate(*args)
    found = re.search(r"(?m)^draft\t([A-Za-z0-9_-]+)\t", out.stdout)
    if out.returncode != 0 or not found:
        return {"name": path.stem, "status": "failed", "why": why(out)}
    return {"name": path.stem, "status": "unshown", "draft_id": found.group(1)}


def offer(cfg: dict) -> int:
    """Every desk draft not yet shown: into Gmail drafts, then to the operator. Returns how many were shown."""
    if mode(cfg) != "ask":
        return 0
    shown = 0
    with lock(cfg):
        known = {r["name"]: r for r in records(cfg)}
        for path in sorted((desk.place(cfg) / "outbox").glob("*.md")):
            record = known.get(path.stem)
            if record is None:
                record = make(cfg, path)
                save(cfg, record)
                if record["status"] == "failed":
                    desk.telegram_send(desk.bot_token(cfg), desk.operator_id(),
                                       f"The draft {path.stem} could not be put in Gmail: {record['why']}")
            if record["status"] == "unshown":
                show(cfg, record)
                shown += 1
    return shown


ADDRESS = re.compile(r"[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+")


def hand(cfg: dict, text: str, source: str = "") -> dict:
    """A draft written elsewhere (Bilskirnir's draft block, plan 259 track D) is put on the desk's outbox, where the
    letters gate takes it like any desk draft: into Gmail drafts, shown to the operator with two buttons, sent only on
    his yes. Handing never sends. Returns {"name", "mode", "shown"}; refuses a draft without one To address, a
    Subject and words."""
    fields, body = parse_draft(text.replace("\r\n", "\n"))
    to, subject = fields.get("To", "").strip(), fields.get("Subject", "").strip()
    if not ADDRESS.fullmatch(to):
        raise desk.Refused("a letter needs one address on its To line (To: name@example.com)")
    if not subject or "\n" in subject:
        raise desk.Refused("a letter needs a Subject line")
    if not body.strip():
        raise desk.Refused("a letter needs words after its header")
    head = [f"To: {to}", f"Subject: {subject}"]
    if fields.get("Reply-To-Id"):
        head.append(f"Reply-To-Id: {desk.safe_id(fields['Reply-To-Id'])}")
    if source:
        head.append(f"Handed-By: {desk.safe_id(source)}")
    slug = re.sub(r"[^a-z0-9]+", "-", subject.lower()).strip("-")[:40] or "letter"
    with lock(cfg):
        outbox = desk.place(cfg) / "outbox"
        base = name = f"{time.strftime('%Y%m%d-%H%M%S')}-{slug}"
        n = 1
        while (outbox / f"{name}.md").exists():
            n += 1
            name = f"{base}-{n}"
        desk.write_private(outbox / f"{name}.md", "DRAFT — not sent\n" + "\n".join(head) + "\n\n" + body.strip("\n") + "\n")
    shown = offer(cfg) if mode(cfg) == "ask" else 0
    return {"name": name, "mode": mode(cfg), "shown": shown}


def decide(cfg: dict, ref: str, yes: bool) -> str:
    """The operator's answer to one shown letter. Returns the sentence to give them."""
    with lock(cfg):
        record = next((r for r in records(cfg) if r.get("ref") == ref and r.get("status") == "offered"), None)
        if record is None:
            return "That button is old or already answered. Nothing was sent now."
        to = record["text"].splitlines()[0]
        if not yes:
            record["status"] = "declined"
            save(cfg, record)
            return f"Not sent ({to}). The draft stays in your Gmail drafts."
        draft_id = record["draft_id"]
        if digest(live_bytes(draft_id)) != record["sha"]:
            show(cfg, record)
            return "The draft changed after you saw it. Nothing was sent. Read the new one and answer again."
        word = approve("approve", draft_id)
        if word.returncode != 0 or record["sha"][:16] not in word.stdout:
            approve("revoke", draft_id)
            return f"Not sent: the approval did not match the letter you saw ({why(word)})."
        out = gate("send", draft_id)
        if out.returncode != 0:
            approve("revoke", draft_id)  # one press, one word: a failed send needs a new one
            return f"Not sent: {why(out)}"
        record["status"] = "sent"
        save(cfg, record)
        return f"Sent ({to})."
