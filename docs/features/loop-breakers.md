# Loop breakers: a loop that goes wrong stops by itself

This page says what stops an automated loop, and how to see why one ended.

## What stops a loop

| Breaker | What it does |
|---|---|
| No progress | A worker that makes the same tool call, with the same arguments, three times in a row is interrupted. Its status says `blocked: no progress` and the helm is woken once. The stall sweep checks this every ten minutes. |
| Run cap | The judge is seated at most three times for one pull request head. Then the loop ends `escalated`. A fix worker is already limited to three per pull request. |
| Daily cost cap | The `rework` and `judge` loops may each spend 25 USD a day. Over that, the running worker is interrupted, no new one is seated, and the loop ends `budget`. |
| One side effect, once | A repeated answer comment, "still red" comment, ticket, release flip or wake not yet shown is skipped, and says so. |

The merge door (`pr-seal.sh`) and the judge's comment door (`judge-merge.sh`) are not wired to these keys yet.

## Changing the caps

Set `YMIR_LOOP_COST_CAP_USD` for every loop, or `YMIR_LOOP_COST_CAP_REWORK_USD` for one loop. A worker sent by hand
has no cost cap unless you set one, for example `YMIR_LOOP_COST_CAP_ERRAND_USD`.

The cost is the harness's own figure for the session. Where it records none, the tokens are priced from the model
catalogue (`bin/model/catalog.sh --price <provider/model>`). A model with no price counts as nothing.

## Seeing and clearing

```
bin/agents/breaker.sh report --days 7
```

Every loop end is one of `success`, `no-op`, `blocked`, `budget` or `escalated`. To let a goal be tried again:

```
bin/agents/breaker.sh reset <goal>
```

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: new page, for the breaker of plan 304 phase 4.
- 2026-12-14 — Eindri rework-1155-on-whynot: a wake is skipped only while no drain has shown it (PR #1155, judge item 1).
