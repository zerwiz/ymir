# The dispatcher and the session head read the questions and the problem register

## What was wrong

The problem register had no reader. The dispatcher read only the mail desk and the wake queue, so it had proposed
nothing for days while questions waited and open rows had no plan.

## What was built

- `bin/dispatch` also proposes each unanswered question and each open register row with no plan, after wakes and mail.
- The session head prints one line per problem register: open rows, and those with no owner.

## Proof

- `python3 bin/dispatch/tests/test_dispatch.py` → all pass.

## CHANGE LOG

- 2026-12-14 — wire-the-unwired: written (audit rows P-0062, P-0063).
