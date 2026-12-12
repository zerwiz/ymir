# Retired 2026-12-11 — the collaboration kit's board road

**What this was.** The part of `bin/collab/kit/` that put a project's plans and tickets on its board:
`scripts/board_sync.py` (plan, ticket and document headers onto Plane cards), `scripts/board_move.py` (move a Plane
card to another project), `docs/board-sync.md`, `plans/PLAN-ROAD.md` (how a project's plans reach its board),
`plans/board.yaml.example`, `plans/.board.json.example`, `plans/board-topics.yaml.example`, and
`bin/collab/tests/test_board_sync.py`.

**Why it went (Gimlé plan 359, 2026-12-11).** The Allfather retired Plane: it was never used and held no data worth
keeping, and its containers are gone from the server. Question 1 of the plan was settled at his word: the board's
jobs — plans as cards, agents' work items, the MCP card tools — retire with Plane, and are never pointed at another
company's board. Gimlé retired its side in zerwiz/gimle#103. Moved here, not deleted (RULES/11); nothing here runs.

**What was kept.** Every other part of the kit: the baton, the gates, the hooks, the fix notes, the areas, the
reviews, `status.py` and the rest. A project's plans stay where they are written.

## CHANGE LOG

- 2026-12-11 — written when the board left Ymir (Gimlé plan 359), by the worker of errand plane-leaves-gimle.
