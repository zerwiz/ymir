## forge · unversioned · 2026-12-11 — the retry is not its own waiter, and a held verdict wakes once

The judge of #1037 (second round, head `08c41cc39`) found two faults in the previous answer:

1. `bin/forge/judge-merge.sh`'s waiting-guard matched the firing retry's own timer. systemd still lists that elapsed
   timer while its service runs, so hop 2 said "already waiting" and only one retry ever ran.
2. A held NEEDS-REWORK stays unsettled, so `act` runs on every pass, and `wake_author` had no per-head guard. The
   author's seat was woken again on every sweep for up to two hours.

### What changed

- Each retry is handed its own unit name (`--setenv=YMIR_SEAL_RETRY_SELF=<unit>`), and the waiting-guard leaves that
  timer out.
- `wake_author` runs once per review and head (`.reviewed/<rid>.<head>.woke-author`).

### Proof

- `bash bin/forge/tests/test_judge_merge.sh`: 96 passed, 0 failed. New: hop 2 with the timer list naming its own
  elapsed `…-1.timer` schedules `…-2`; each retry carries its own name; three passes over a held verdict wake the
  author once.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator. Source: the judge's verdict on PR 1037, head
  `08c41cc39`, items 1 and 2.
