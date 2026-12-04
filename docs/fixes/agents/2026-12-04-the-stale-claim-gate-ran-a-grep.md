# The stale-claim gate proved the spine by grep, not by running it

**Component:** agents · **Date:** 2026-12-04

## What was wrong

Gate row `9160-review-stale-claim` was added to catch a regression in the review spine's claim block
(`bin/agents/eindri-review-spawn.sh`, the stale-adopt path). Its section 4 only grepped the spine's source for three
strings. A change to the logic that kept the strings (for example, dropping `--adopt-stale` from the retry) stayed
green, so the gate could not catch the regression it exists for.

## The fix

`bin/agents/tests/test_review_stale_claim.sh` now cuts the spine's claim block out of `eindri-review-spawn.sh` by its
own section markers and executes it against the real `claim.sh` in a throwaway home, with `skip` and `release_claim`
stubbed to report instead of exiting:

- a free claim is taken and the spine proceeds;
- a live holder on the same head stands the seat down, and what it held is released, with no adopt;
- once the holder is stale, the spine adopts the claim, says so, proceeds, and the ledger names the adopter.

The greps remain only as smoke.

## Proof

17 assertions pass. Three mutations, each run by hand (corrected 2026-12-04 — earlier lines said "three ... while
every grep still passes", then attached the right count to the wrong mutation):

- only `--adopt-stale` deleted from the spine's retry: **13 passed, 4 failed** — three behavioural assertions (the
  stale adopt proceeds, does not stand down, the ledger names the adopter) and the smoke grep;
- the stale-adopt stanza removed, its strings parked in a comment: **13 passed, 4 failed** — four behavioural
  assertions, while the smoke grep still passes;
- the whole claim block removed, its strings kept in a comment: **11 passed, 6 failed** (10 / 7 with the section
  markers gone too) — with the block gone no claim is taken at all, so the free-claim case fails as well.

The 17-assertion counts above are a record of the first cut. The counts against the 26-assertion test as shipped are
in the correction at the foot of `2026-12-04-the-mutation-counts-name-their-mutation.md`.
