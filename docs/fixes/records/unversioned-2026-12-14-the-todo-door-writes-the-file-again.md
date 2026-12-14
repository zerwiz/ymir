# Nanna's to-do tools failed with `unknown tool list_cards`

**Date:** 2026-12-14 · **Component:** records (`bin/records/todo.sh`, `bin/records/todo_file.py`), with voice
(`bin/voice/voice_tools.py`), mcp (`bin/mcp/ymir-mcp.py`), day (`bin/day/night_report.py`) and gates.

## What broke

`todo_list`, `todo_add` and `todo_done` all failed. So did `todo.sh`, the night report's read and the daily
briefing's add.

## Cause

The to-do door filed cards through the board's tools (`list_cards`, `create_card`, `update_card`). The board was
retired on 2026-12-11 and its MCP server stopped serving them. The door was not moved in that change. Writes made
while the server was unreachable sat in `state/todo-board-queue.jsonl` and could never be sent.

## Fix

- `bin/records/todo_file.py` is the door behind `todo.sh`. It writes `life/personal/me/todo.md`, with the same
  verbs (`add · list · move`), plus `remove`. It needs no network.
- Queued board writes are added to the file before the next verb runs, or by `todo.sh flush`.
- Nanna's tools call that module. Their own second copy of the file code is gone. An item's id now survives a tick.
- The board code and its test moved to `docs/reference/retired/todo-board/`.

## Proof

`python3 bin/records/tests/test_todo_file.py` (gate `to-do-door`) covers the shell verbs, the queue and Nanna's
four tools on a fenced home.
