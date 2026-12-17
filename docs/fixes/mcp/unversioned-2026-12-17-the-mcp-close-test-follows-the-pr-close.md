# 2026-12-17: the MCP errand-close test follows the PR-based close

**Component:** mcp · **Found by:** review of PR 1296 (gather batch)

## What was wrong

The gathered branch carried `bin/mcp/tests/test_errand_close.py` written against an older shape of
`ymir_errand close` that took an `evidence=` keyword. The door on main (PR #1052) closes through
`bin/agents/eindri-acclaim.sh` with `--pr auto` (or the PR url the caller gives) and has no
`evidence` argument, so the test raised `TypeError: ymir_errand() got an unexpected keyword
argument 'evidence'` and no gate ran it.

## The fix

The test is rewritten against the door as it is on the branch:

- a done close passes `--pr auto` to `eindri-acclaim.sh` (or the explicit PR url the caller names);
- a close that is not done carries no `--pr` and makes no done claim;
- every close then exits the seat through `eindri-control.sh exit`;
- a close never hands the errand id to `seats.sh`, which takes a pane id.

## Proof

`python3 bin/mcp/tests/test_errand_close.py` — 8 checks pass. The new gate `mcp-errand-close` runs it.

## CHANGE LOG

- 2026-12-17 — rewritten against the PR-based close and wired into gate `mcp-errand-close`.
