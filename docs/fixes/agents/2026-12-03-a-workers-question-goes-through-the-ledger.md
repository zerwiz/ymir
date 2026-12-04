# Agents: a worker's question goes through the decisions ledger before anyone is woken

**Plan 388, done-means 1 (a second worker raising a recorded question is pointed at its id). Built 2026-12-03.**

## Why

The ledger (`bin/agents/decision.sh`) existed, but the terminal act that files a worker's question did not read it.
A question already answered was filed again and waited for the operator again.

## What changed

`bin/agents/eindri-acclaim.sh`, on `--terminal needs-decision`, runs `decision.sh ask` with the question, the errand as
a blocker and the errand as the asker:

| The ledger says | What happens |
|---|---|
| answered | The answer goes straight back to the worker through `eindri-answer.sh`, and the shelf is marked. The operator is not asked again. |
| open | The errand joins that decision's blocks, so the answer will reach it. |
| new, with `recommend:` and `why:` in the line or the question file | It is recorded as a new decision. |
| new, with no recommendation | It is not recorded, and the act says why. The question stays on the shelf as before. |

The ledger never holds back the wake or the status line. `YMIR_ACCLAIM_DECISION_DOOR` points the act at another door
(for tests).

## Tests

`bin/agents/tests/test_acclaim_decision.sh` (new), 5 checks: answered, open, new with a recommendation, new without
one, and that the status line still lands.

## Waits

Seeding the live ledger from today's questions (each needs reading and a recommendation), Telegram buttons for a
decision, and waking on an answer given outside the door.
