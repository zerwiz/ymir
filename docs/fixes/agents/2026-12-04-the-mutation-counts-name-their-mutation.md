# The stale-claim notes name each mutation with its own count

**Date:** 2026-12-04 · **Component:** agents (the review spine's stale-claim gate)

## What was wrong

`2026-12-04-the-stale-claim-gate-ran-a-grep.md` and `2026-12-04-a-dead-seat-held-the-judge.md` gave the right count
(four red) to the wrong mutation: they said "the claim block removed", which measures 11 passed / 6 failed. The
13 / 4 belongs to removing the stale-adopt stanza alone.

## The change

Both notes now list each mutation with its own measured count: `--adopt-stale` deleted → 13 / 4 (three behavioural
and the smoke grep); the stale-adopt stanza removed, strings parked in a comment → 13 / 4 (four behavioural, smoke
green); the whole claim block removed → 11 / 6 (10 / 7 with its markers gone, re-measured here as 10 / 7 with a bare
comment in its place). No code changed.

## Correction (2026-12-04)

The counts above belong to the 17-assertion first cut of `bin/agents/tests/test_review_stale_claim.sh`. The test
grew to 26 assertions when the second death signal (`stale_holder_dead`) landed in `26a3f0f22`, and the six refusal
assertions and two adopts that came with it sit behind the stale-adopt stanza. Re-measured at `4065970a` against the
26-assertion test:

- every `--adopt-stale` token deleted: **22 passed, 4 failed** (three behavioural and the smoke grep);
- the stale-adopt stanza removed, its strings parked in a comment: **19 passed, 7 failed** (seven behavioural, smoke
  green);
- the whole claim block removed with its opening marker, a bare comment in its place: **8 passed, 18 failed** (9 / 17
  when the opening marker is kept and only the block's body goes).
