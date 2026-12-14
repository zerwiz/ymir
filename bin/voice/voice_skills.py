#!/usr/bin/env python3
# card:
#   id: voice-skills
#   does: list and read the voice assistant's own skills shelf in the private home
#   when: what can Nanna do; the voice's skills; read one of her skills; her shelf
#   run: python3 bin/voice/voice_skills.py list
#   effect: read
#   test: bin/voice/tests/test_voice_skills.sh
#   reason: skill-find searches the house's shelves for agents; this is the voice assistant's private shelf, read into her opening context and refreshed on every turn
# end card
"""voice_skills.py — the voice assistant's own skills shelf.

The assistant's skills are hers, not the house's: one folder per skill, each with a
SKILL.md, under `<home>/state/voice/skills/` (private, RULES/04). This module reads the
shelf; nothing is cached, so a skill written or changed is seen on the next read with no
restart.

The index (every skill's name and description) reaches her opening context through the
`skills` tool's description: voice_tools.py builds it, voice-toolbox.py serves it fresh
to the window, and head-proxy.py refreshes it on every turn of an online head.

    python3 bin/voice/voice_skills.py list
    python3 bin/voice/voice_skills.py read <name>
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("voice_skills.py — the voice assistant's own skills shelf: list | read <name>")
    raise SystemExit(0)

import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import voice_mcp  # noqa: E402  (its _home() resolves the home when none is named)

TOOL = "skills"
_INDEX_LIMIT = 6000
_HOME: Path | None = None

BASE_DESCRIPTION = (
    "Your own skills: the exact steps for what you can do. Before you act on a request one of them covers, "
    "call this with its name and follow the steps. With no name it lists them as they are now."
)


def shelf() -> Path:
    global _HOME
    if _HOME is None:
        named = os.environ.get("YMIR_HOME")
        _HOME = Path(named) if named else voice_mcp._home()
    return _HOME / "state" / "voice" / "skills"


def _header(text: str) -> dict[str, str]:
    """The `key: value` lines between the first two `---` marks."""
    out: dict[str, str] = {}
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return out
    for line in lines[1:]:
        if line.strip() == "---":
            return out
        key, sep, value = line.partition(":")
        if sep and key.strip() and not key.startswith(" "):
            out[key.strip()] = value.strip().strip('"')
    return {}


def skills() -> list[dict[str, str]]:
    """Every skill on the shelf, by folder name. A folder without a readable SKILL.md is skipped."""
    found = []
    try:
        folders = sorted(p for p in shelf().iterdir() if p.is_dir())
    except OSError:
        return []
    for folder in folders:
        try:
            head = _header((folder / "SKILL.md").read_text(encoding="utf-8", errors="replace"))
        except OSError:
            continue
        found.append({"name": folder.name, "description": head.get("description", "(no description)"),
                      "status": head.get("status", "untested")})
    return found


def index_text() -> str:
    rows = []
    for s in skills():
        mark = "" if s["status"].startswith("working") else f" [{s['status']}]"
        rows.append(f"- {s['name']}{mark}: {s['description']}")
    return "\n".join(rows)[:_INDEX_LIMIT]


def describe() -> str:
    """The `skills` tool's description with the index as it stands now."""
    index = index_text()
    return f"{BASE_DESCRIPTION}\n{index}" if index else BASE_DESCRIPTION


def read(name: str) -> str | None:
    """One skill's text, or None. Only a folder on the shelf can be named, never a path."""
    if name not in {s["name"] for s in skills()}:
        return None
    return (shelf() / name / "SKILL.md").read_text(encoding="utf-8", errors="replace")


def refresh_request(doc: dict) -> bool:
    """Put the current index into one chat-completions request. True when the request changed.

    Only a request that carries tools is a turn of the conversation. When the window loaded the
    `skills` tool, its description is replaced; a window that loaded its tools before the tool
    existed gets the index at the end of its system message instead."""
    tools = doc.get("tools")
    if not isinstance(tools, list) or not tools:
        return False
    for tool in tools:
        fn = tool.get("function") if isinstance(tool, dict) else None
        if isinstance(fn, dict) and fn.get("name") == TOOL:
            fresh = describe()
            changed = fn.get("description") != fresh
            fn["description"] = fresh
            return changed
    index = index_text()
    messages = doc.get("messages")
    if not index or not isinstance(messages, list):
        return False
    for message in messages:
        if isinstance(message, dict) and message.get("role") == "system" and isinstance(message.get("content"), str):
            message["content"] += (
                "\n\nYour own skills (read one with read(path='state/voice/skills/<name>/SKILL.md') "
                f"before the task it covers):\n{index}")
            return True
    return False


def main(argv: list[str]) -> int:
    if argv[1:2] == ["list"]:
        print(index_text() or "no skills on the shelf")
        return 0
    if argv[1:2] == ["read"] and len(argv) > 2:
        text = read(argv[2])
        if text is None:
            print(f"error: no skill named {argv[2]}", file=sys.stderr)
            return 1
        print(text)
        return 0
    print("usage: voice_skills.py list | read <name>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
