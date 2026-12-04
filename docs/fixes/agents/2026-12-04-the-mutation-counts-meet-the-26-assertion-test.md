# The mutation-counts note meets the 26-assertion test

**Date:** 2026-12-04 · **Component:** agents (the review spine's stale-claim gate)

## What was wrong

`2026-12-04-the-mutation-counts-name-their-mutation.md`, the note written to make the mutation counts true, stated
its three counts in the present tense (13 / 4, 13 / 4, 11 / 6). Those were measured against the 17-assertion first
cut; the shipped test runs 26, so every count was false and two understated the failures.

## The change

A dated correction is appended to that note with the counts re-measured at `4065970a` against the 26-assertion test:
22 / 4, 19 / 7, and 8 / 18 (9 / 17 with the opening marker kept). The Proof of
`2026-12-04-the-stale-claim-gate-ran-a-grep.md` now points at that correction. No code changed.
