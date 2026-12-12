# Retired 2026-12-11 — the tests of the board doors

**What this was.** `tests/test_plan_sync.py` (plan sync against a stub board), `tests/test_collab_publish_contract.py`
(`collab.sh publish` over the contract) and `bin/gates/tests/test_card_door.sh` (the card door against a fake
Trello). A test is retired only with the capability it proved (RULES/11): these three proved `bin/boards/` and
`bin/collab/publish.py`, which left together.

**Why it went (Gimlé plan 359, 2026-12-11).** The Allfather retired Plane: it was never used and held no data worth
keeping, and its containers are gone from the server. Question 1 of the plan was settled at his word: the board's
jobs — plans as cards, agents' work items, the MCP card tools — retire with Plane, and are never pointed at another
company's board. Gimlé retired its side in zerwiz/gimle#103. Moved here, not deleted (RULES/11); nothing here runs.

## CHANGE LOG

- 2026-12-11 — written when the board left Ymir (Gimlé plan 359), by the worker of errand plane-leaves-gimle.
