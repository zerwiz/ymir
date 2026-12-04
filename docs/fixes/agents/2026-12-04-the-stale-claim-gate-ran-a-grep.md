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

17 assertions pass. With `--adopt-stale` removed from the spine by hand, three assertions turn red while every
grep still passes.
