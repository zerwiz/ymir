# Retired 2026-12-11 — the board doors (`bin/boards/`)

**What this was.** Ymir's board contract and its doors (plan 335, *the split*): `card.sh`/`card.py`/`cardlib.py` (the
one door every card passed through, with the card contract), `card_audit.py`, `report.sh`/`report.py` (the card
ledger), `plan-sync.sh`/`plan_sync.py` (a project's plan ledger as whole cards), `plan-card-after.sh` (the card that
followed each new or appended plan), `board_adapter_mcp.py` and `board_adapters.py` (the `mcp`, `file`, `github` and
`trello` adapters), `arm-members.sh`/`arm_members.py` (every arm holder a board member), and their tests. With them:
`.agents/config/board-topics.yaml.example` and `.agents/config/cards.yaml.example` (and their rows in
`.agents/home-contract.yaml`).

**Why it went (Gimlé plan 359, 2026-12-11).** The Allfather retired Plane: it was never used and held no data worth
keeping, and its containers are gone from the server. Question 1 of the plan was settled at his word: the board's
jobs — plans as cards, agents' work items, the MCP card tools — retire with Plane, and are never pointed at another
company's board. Gimlé retired its side in zerwiz/gimle#103. Moved here, not deleted (RULES/11); nothing here runs.

**What changed where it was called.**

- `bin/records/plan.sh`: no board floor for the next number and no card after `new`; the ledger, origin's copy and
  the heart's claim number a plan.
- `bin/records/note.sh` and `bin/vault/home-sync.sh ship`: no card after an append or a ship.
- `bin/mcp/ymir-mcp.py`: the `ymir_board_sync` tool and its row in `bin/mcp/doors.yaml`.
- `bin/day/night_report.py`: the project boards' `decision` cards (`--no-board` is accepted and ignored).
- `bin/time/daily-line.sh`: the cards half (it read Plane's API directly).

**What was kept.** The plan ledger and every plan tool; the to-do door (`bin/records/todo.sh`, `todo_board.py`,
MCP `ymir_todo_board`), which reaches a board only through the home's `config/todo-board.yaml` and skips cleanly
without it; Snotra's Trello doors, which serve a client's Trello and never touched Plane.

## CHANGE LOG

- 2026-12-11 — written when the board left Ymir (Gimlé plan 359), by the worker of errand plane-leaves-gimle.
