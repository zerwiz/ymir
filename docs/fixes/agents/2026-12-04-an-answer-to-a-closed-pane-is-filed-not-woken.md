# An answer to a pane that has closed is filed, not woken

**Date:** 2026-12-04 · **Component:** agents · **Found by:** plan 381, after #966 and #971 built the road back

## What broke

`reply.py` answers whoever sent a message. When that sender's pane had closed, the road refused and `to_arm` queued an
"undelivered answer" wake for the arm holder, whether or not the closed pane was owed anything. A finished worker's pane
is closed by design, so every answer to a finished worker came back as a wake.

## The fix

- `to_arm` now asks `finished_errand(pane)`: the state shelf's `<id>.meta` that names this pane as its window, and its
  `<id>.status` last line. A pane that is gone (eindri-send says `no agent stands in`) and whose errand has `done`,
  `failed`, `unproven`, `false-done`, `blocked` or `stopped` is **filed** in `replies/dropped/answers.log` with its
  errand and the line, and no wake is queued.
- Every other case keeps the wake: a pane gone with its errand still working, a pane gone with no recorded errand, a
  busy input box, a refused terminal, Telegram or Hermes. The target may still have been owed something.

## The test

`bin/agents/tests/test_reply.sh` gains three cases on a fake herdr with a gone pane: errand finished (filed, no wake),
errand working (wake), no errand recorded (wake). All 59 cases pass.

## CHANGE LOG

- 2026-12-04 — written with the fix.
