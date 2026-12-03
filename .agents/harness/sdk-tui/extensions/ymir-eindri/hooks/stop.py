#!/usr/bin/env -S python3 -I
"""stop.py — the `stop` hook of the ymir.eindri extension (an `sdk-tui` worker).

The program runs a hook with a cleared environment (PATH, HOME and a few more) and the moment as JSON on stdin:
`session_id`, `transcript_path` (the session's JSON-lines file), `cwd`, `stop_hook_active`. So the hook:

  1. takes back the pane and the house's variables (HERDR_*, YMIR_*, XDG_*) from its parent, the agent program,
     which runs in the herdr pane — reply.sh proves the pane against the process ancestry all the same;
  2. GUARD: inside an errand (YMIR_ERRAND_ID, or a branch eindri/<id>) with a recorded return address, the turn may
     not end until `bin/agents/answer.sh guard <id>` passes: exit 2, the reason on stderr, becomes the next prompt.
     A second stop in the same turn (`stop_hook_active`) is let go, so a broken door never traps a session;
  3. ANSWER: the turn that ended is read from the session file — the message that opened it and the last thing
     the agent said — and handed to `bin/agents/reply.sh --turn-end`, which answers a stamped sender once.

It never blocks for long and never prints to stdout (stdout is the program's channel for context).
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve()
TREE = HERE.parents[5]  # <tree>/.agents/harness/sdk-tui/extensions/ymir-eindri/hooks/stop.py
KEEP = ("HERDR_", "YMIR_", "XDG_", "BROKK_")


def parent_env() -> dict[str, str]:
    """The house's variables, from the agent program that ran this hook."""
    env = dict(os.environ)
    try:
        raw = Path(f"/proc/{os.getppid()}/environ").read_bytes()
    except OSError:
        return env
    for item in raw.split(b"\0"):
        name, sep, value = item.decode("utf-8", "replace").partition("=")
        if sep and name.startswith(KEEP) and name not in env:
            env[name] = value
    return env


def errand_of(cwd: str, env: dict[str, str]) -> str:
    if env.get("YMIR_ERRAND_ID"):
        return env["YMIR_ERRAND_ID"]
    try:
        branch = subprocess.run(
            ["git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD"],
            capture_output=True, text=True, timeout=5,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""
    return branch[len("eindri/"):] if branch.startswith("eindri/") else ""


def state_dir(env: dict[str, str]) -> Path:
    if env.get("YMIR_STATE_DIR"):
        return Path(env["YMIR_STATE_DIR"])
    base = env.get("XDG_STATE_HOME") or str(Path(env.get("HOME", "~")).expanduser() / ".local" / "state")
    return Path(base) / "ymir"


def text_of(content: object) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
    return ""


def last_turn(transcript: str) -> tuple[list[dict], str]:
    """The message that opened the last turn, and the agent's last words after it."""
    opened: list[dict] = []
    answer = ""
    with open(transcript, encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            try:
                entry = json.loads(raw)
            except ValueError:
                continue
            if entry.get("kind") != "message":
                continue
            said = text_of(entry.get("content"))
            if entry.get("role") == "user" and entry.get("provenance", "user") == "user" and said:
                opened = [{"id": entry.get("id"), "text": said, "since": 0}]
                answer = ""
            elif entry.get("role") == "assistant" and said:
                answer = said
    return opened, answer


def main() -> int:
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        return 0
    env = parent_env()
    cwd = str(payload.get("cwd") or os.getcwd())
    env.setdefault("YMIR_ROOT", str(TREE))

    errand = errand_of(cwd, env)
    if errand and not payload.get("stop_hook_active"):
        if (state_dir(env) / f"{errand}.replyto").exists():
            guard = subprocess.run(
                ["bash", str(TREE / "bin" / "agents" / "answer.sh"), "guard", errand],
                capture_output=True, text=True, env=env, cwd=cwd, timeout=40,
            )
            if guard.returncode != 0:
                why = (guard.stdout + guard.stderr).strip() or "the report is not filed"
                print(f"You cannot end this errand yet: {why}", file=sys.stderr)
                return 2

    transcript = payload.get("transcript_path") or ""
    if not transcript or not Path(transcript).is_file():
        return 0
    messages, answer = last_turn(transcript)
    if not answer:
        return 0
    doc = {"session": payload.get("session_id"), "answer": answer, "messages": messages}
    # Detached: the answer is delivered after the hook returns, so the turn's end is never held up by a slow road.
    child = subprocess.Popen(
        ["timeout", "140", "bash", str(TREE / "bin" / "agents" / "reply.sh"), "--turn-end"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        env=env, cwd=cwd, start_new_session=True,
    )
    assert child.stdin is not None
    child.stdin.write(json.dumps(doc).encode())
    child.stdin.close()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # noqa: BLE001 - a hook that fails must say why and let the turn end
        print(f"ymir.eindri stop hook: {exc}", file=sys.stderr)
        sys.exit(0)
