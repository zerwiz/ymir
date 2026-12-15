# The to-do — one list, one door

## What it is

Your personal to-do is one file in your private home: `life/personal/me/todo.md`. Every house writer goes through
one door, `bin/records/todo.sh`. That includes Nanna's voice tools, the night report and any agent over MCP
(`ymir_todo_board`). The page keeps its old name: the list was cards on a board until the board was retired.

## What you need

Nothing to set up. The door finds your home by itself.

## The commands

| Command | What it does |
|---|---|
| `todo.sh add "<what>" --lane Today --due 2026-12-01` | adds one item and prints its id |
| `todo.sh list [--lane Waiting]` | lists the items with their ids |
| `todo.sh move <id> Done` | ticks an item; any other lane opens it again |
| `todo.sh remove <id>` | takes one item out of the file |
| `todo.sh flush` | adds what was still queued for the retired board |
| `todo.sh status` | shows the file, the open count and the queue |

The lanes are `Inbox · Today · This week · Waiting · Someday · Done`. You may name an item by its id or by words
from it.

## Limits

- The same open words are not added twice.
- A new item lands under *Added in conversation* in your half.
- The file is shared between your machines by the home's own sync, not by this door: after each write the door
  ships the file through `bin/vault/home-sync.sh ship`, so a dirty to-do list never holds the home clock.
- Cards made on the board and never written to the file are not brought back.

## If it does not work

- `no item matches` means the id or the words are wrong. Run `todo.sh list` and use an id from it.
- `queued` above 0 in `todo.sh status` means a row could not be read. Look in `state/todo-board-queue.jsonl`.

## CHANGE LOG

- **2026-11-20** — written with the change it describes.
- **2026-12-14** — Eindri rodd-todo on whynot: rewritten for the file. The board's card tools were retired
  (2026-12-11), so every verb was refused. Source: the errand brief and `docs/fixes/records/`.
- **2026-12-15** — Eindri fix-plan-442: each write ships through the home door and the clock's `RECORDS` list names
  the to-do file (P-0167). Source: plan 442.
