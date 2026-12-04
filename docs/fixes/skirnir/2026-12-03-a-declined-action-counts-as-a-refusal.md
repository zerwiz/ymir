# Skírnir: an action he declines counts as a refusal

**Plan 390, phase 1 (the fault the refusal inventory found). Fixed 2026-12-03.**

## Why

Skírnir declines every action ("send", "book", "move", …) and says so. But `answer()` returned `refused: false` for it,
because the flag looked only at `intent == "unknown"`. The refusals he gives most were never counted.

## What changed

`systems/skirnir/services/skirnir.py`: `refused` is true for an unknown question, a declined action, and any intent that
ends in `-refused`. The words he says are unchanged.

## Tests

`systems/skirnir/services/test_mind.py`: "send the report to the partner" now comes back `refused: true` with intent
`action`.

## Not changed

The remake itself (the charter, the home, the walls of plan 101, the bot, sending) waits on the operator's four answers
in plan 390. The card's `bin/skirnir/*` path, which does not exist, is also his to widen.
