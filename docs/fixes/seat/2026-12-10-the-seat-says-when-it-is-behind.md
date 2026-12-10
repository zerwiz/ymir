# The seat says when it is behind origin

**Date:** 2026-12-10 · **Component:** seat (plan 405, F11, F13)

## What was wrong

A seat's own Ymir checkout was 2534 commits behind origin/main and its home 61 behind, and nothing said so. A plan
number was then taken by hand on the stale home, and another seat already held it.

## The fix

`bin/time/seat-currency.sh` compares the seat's main checkout (asked of git) and its home (from `hoard-lib.sh`)
with their upstreams after one bounded fetch (`YMIR_CURRENCY_FETCH_TIMEOUT`, default 8 s; skipped under
`YMIR_OFFLINE=1`). It names each tree as current, behind, diverged or unverified, and prints the one safe command for
a tree that is behind. It never pulls. The Sága head prints its `--head` lines under NEEDS THE ALLFATHER, and it is
silent when both trees are current. `plan.sh new` already refuses on a home that is behind (Rule 45,
`.agents/tests/plan-ledger-fresh.test.sh`). F13 came from a number taken by hand, outside that door.

## Proof

`bin/time/tests/test_seat_currency.sh`, made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
