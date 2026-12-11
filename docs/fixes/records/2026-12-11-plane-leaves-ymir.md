# Plane leaves Ymir: the board doors, the plan cards and the board-engine ward retired

**Date:** 2026-12-11 · **Component:** records (`bin/boards/`), with `bin/collab/`, `bin/mcp/`, `bin/day/`,
`bin/time/` and a ward in `bin/gates/` · **Plan:** Gimlé plan 359 §6, the Ymir side (Gimlé's side is zerwiz/gimle#103)

## What was wrong

The Allfather retired Plane, and its containers are gone from the server. Question 1 of plan 359 was settled at his
word: the board's jobs (plans as cards, agents' work items, the MCP card tools) retire with Plane, and are never
pointed at another company's board. Ymir still carried those jobs: every new plan, appended note and shipped plan
called `plan-card-after.sh`, `plan.sh` asked the board for its highest number, an MCP tool synced plans onto
the board, the night report and the daily line read cards, and a ward guarded an engine that no longer exists.

## What changed

Moved, not deleted (RULES/11), each with a `RETIRED.md`, under `docs/reference/retired/`:

| Directory | What moved there |
|---|---|
| `boards/` | all of `bin/boards/` (the card door, the plan sync, the adapters, the card ledger, arm members, their tests), `.agents/config/board-topics.yaml.example`, `.agents/config/cards.yaml.example` |
| `board-engine-guard/` | `bin/gates/guards/board-engine-guard.sh` and its test |
| `collab-publish/` | `bin/collab/publish.py` |
| `collab-kit-board/` | the kit's board road: `board_sync.py`, `board_move.py`, `board-sync.md`, `PLAN-ROAD.md`, three board examples, `test_board_sync.py` |
| `plan-sync-tests/` | `tests/test_plan_sync.py`, `tests/test_collab_publish_contract.py`, `bin/gates/tests/test_card_door.sh` |

Cut where they were called, the rest kept:

- `bin/records/plan.sh`: no board floor for the next number, no card after `new`.
- `bin/records/note.sh`, `bin/vault/home-sync.sh`: no card after an append or a ship.
- `bin/mcp/ymir-mcp.py` and `bin/mcp/doors.yaml`: the `ymir_board_sync` tool and its row.
- `bin/day/night_report.py`: the project boards' `decision` cards (`--no-board` accepted and ignored).
- `bin/time/daily-line.sh`: the cards half, which read Plane's API directly.
- `bin/collab/collab.sh`: `publish` says it is retired and exits 2.
- `bin/gates/guards.sh`, `.githooks/pre-commit`, `bin/gates/tests/test_guards_judge_their_repo.py`: the
  board-engine ward's three wirings.
- `.agents/home-contract.yaml`: the `board-topics.yaml` and `cards.yaml` rows.
- Feature pages `plan-sync.md`, `the-board-contract.md` and their catalogue rows say *Retired 2026-12-11*;
  `night-report.md` and `naming.md` lose the board's half.

Not changed: the to-do door (`bin/records/todo.sh`, `todo_board.py`, MCP `ymir_todo_board`). It reaches a board only
through the home's `config/todo-board.yaml` and skips cleanly without it. Snotra's Trello doors serve a client's
Trello and never touched Plane. `RULES/41` still names `bin/boards/`: rules change by added lines only, so it is
left for a dated line.

## Proof (this branch, a dev seat)

- `bash bin/gates/guards.sh` (pre-push posture): every ward passes except two findings from this change, both fixed:
  a protected project name in a moved test, and the RETIRED pages' missing CHANGE LOG.
- `python3 bin/gates/tests/test_guards_judge_their_repo.py`: `54 ward(s), 0 failure(s)`.
- `python3 bin/day/tests/test_night_report.py`: `Ran 10 tests … OK`.
- `bash tests/test_plan_finds_the_shelf.sh`: passes (plan numbering with no board).
- `bash bin/collab/tests/test_collab.sh`: `30 passed, 1 failed`, the same as `origin/main` (`test_kit.py`).
- `bash bin/gates/tests/test_new_doors.sh`: the same three failures as `origin/main`; `ymir-mcp: selftest` and the
  remaining tool checks pass.
