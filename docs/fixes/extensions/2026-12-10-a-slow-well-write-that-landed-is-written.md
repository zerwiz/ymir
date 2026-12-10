# A slow well write that landed is reported written

**Date:** 2026-12-10 · **Component:** extensions (plan 405, F10)

## What was wrong

A cold bridge spent 2m18s fetching its embedding model on the first observe. `well_observe` (`.pi/extensions/ymir-well.ts`)
aborted at its timeout and said "the lesson was NOT written" while the episode was stored, so the model wrote it again.

## The fix

`well_observe` reads the well's episode count before the write. On a refused or timed-out answer it reads the count
again. If the count rose, the answer is "written to the well (the well answered slowly …). Do not write it again."
If it did not rise, it is still "NOT written". If the well cannot be counted, the answer says the write's fate is
unknown and asks for a recall first.

## Proof

`.agents/tests/ymir-well-observe-timeout.test.sh` (a fake pi drives the real factory against a slow bridge), made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
