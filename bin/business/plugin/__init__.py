#!/usr/bin/env python3
"""The desk's door, seated into its Hermes home by bin/business/desk.sh.

Runs before Hermes's own authorization, so it decides nothing in the sender's favour: it only drops, or
passes the message on to the allowlist. desk.json beside this file holds the operator's id and whether
speech can be heard. A file that cannot be read drops everything.
"""
import asyncio
import json
import subprocess
import threading
from pathlib import Path

VOICE_OFF = "Voice is off on this desk: no speech provider is configured, so I cannot hear that. Please write it."
_tasks = set()


def _settings() -> dict:
    try:
        return json.loads((Path(__file__).with_name("desk.json")).read_text())
    except (OSError, ValueError):
        return {}


def _value(thing) -> str:
    return str(getattr(thing, "value", thing) or "").lower()


def door(event=None, gateway=None, **_):
    source = getattr(event, "source", None)
    if source is None or _value(getattr(source, "platform", "")) != "telegram":
        return {"action": "skip", "reason": "the desk answers Telegram only"}
    desk = _settings()
    private = _value(getattr(source, "chat_type", "")) in ("dm", "private", "direct")
    if not private or not desk.get("operator") or str(getattr(source, "user_id", "")) != desk["operator"]:
        return {"action": "skip", "reason": "not the operator's private chat"}
    if desk.get("voice") or _value(getattr(event, "message_type", "")) not in ("voice", "audio"):
        return None
    adapters = getattr(gateway, "adapters", None) or {}
    adapter = adapters.get(source.platform)
    if adapter is None:
        return None  # nothing to answer through: let the agent say it (its soul knows voice is off)
    task = asyncio.get_running_loop().create_task(adapter.send(source.chat_id, VOICE_OFF))
    _tasks.add(task)
    task.add_done_callback(_tasks.discard)
    return {"action": "skip", "reason": "voice is off"}


def _desk(*args: str) -> str:
    """Run the desk's own door. The model cannot reach this: only a tap or the end of a turn does."""
    script = _settings().get("desk")
    if not script:
        return "The desk's door is not set. Nothing was done."
    out = subprocess.run(["bash", script, *args], capture_output=True, text=True, timeout=600)
    lines = out.stdout.strip().splitlines()
    return lines[-1] if lines else f"The desk's door failed (exit {out.returncode}). Look in Gmail."


async def pressed(update, context):
    """A tap on a letter's button: the operator, in the private chat, and nobody else."""
    query = update.callback_query
    parts = str(query.data or "").split(":")
    operator = _settings().get("operator")
    chat = getattr(getattr(query, "message", None), "chat", None)
    if (len(parts) != 3 or not operator or str(query.from_user.id) != operator
            or _value(getattr(chat, "type", "")) != "private"):
        await query.answer(text="Not yours to answer.")
        return
    await query.answer()
    said = await asyncio.to_thread(_desk, "letter", "yes" if parts[1] == "y" else "no", parts[2])
    await query.message.reply_text(said)


def turn_ended(**_):
    """Show what the turn drafted, without holding the answer back."""
    threading.Thread(target=_desk, args=("letter", "offer"), daemon=True).start()


def wire(application, adapter):
    from telegram.ext import CallbackQueryHandler
    application.add_handler(CallbackQueryHandler(pressed, pattern=r"^desk:[yn]:[0-9a-f]{24}$"))


def register(ctx):
    ctx.register_hook("pre_gateway_dispatch", door)
    ctx.register_hook("post_llm_call", turn_ended)
    ctx.register_telegram_handler(wire)
