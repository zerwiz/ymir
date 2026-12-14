# The receipt sweep does not wake the arm for old reports

## What was wrong

After days off the clock, `veil.sh sweep` re-delivered every unanswered report at once, days old and about merged pull
requests among them, and exited 1 whenever one was red, so the clock logged each run as a failed job.

## What was built

- A report older than `VEIL_STALE_S` (48 hours), or whose pull requests are all merged or closed, is never resent or
  alarmed again. It stays in `veil.sh pending`; nothing is dropped.
- The sweep exits 0 when it swept. Red items are still counted in its row and shown by the trouble panel.

## Proof

- `bash bin/agents/tests/test_veil.sh` → all pass.

## CHANGE LOG

- 2026-12-14 — wire-the-unwired: written, at the arm's report of a wake flood.
