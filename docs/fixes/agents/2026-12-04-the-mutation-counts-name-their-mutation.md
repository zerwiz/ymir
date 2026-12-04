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
