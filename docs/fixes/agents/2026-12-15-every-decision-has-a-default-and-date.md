# Every decision has a default and a date

**2026-12-15 · component: agents · `bin/agents/decision.py` · `bin/time/nornir-job-decision-sweep.sh` · `bin/time/nornir-job-decision-digest.sh` · `bin/time/saga-session-start.sh`**

## What was wrong

- A decision had no deadline and no default, so an unanswered one blocked workers for ever and the helm re-raised
  it (P-0047, P-0048, P-0053, P-0055, P-0079, P-0086, P-0111, P-0115).
- The session head listed decisions by how many blocks only, with no cap across machines.
- Every new decision sent its own Telegram message, so the operator was woken all day; the approval buttons were
  fed by nothing (P-0055).
- Nothing closed a decision whose plan had been built or retired.

## What was built

- `decision.sh ask` records `default_on` (seven days unless `--default-on YYYY-MM-DD` is given), `reversible` (only
  with `--reversible`) and an optional `--plan`. `--reversible` is refused when the question, recommendation or
  reason touches money, a secret, a public repository or another person; those never default.
- `decision.sh sweep` applies a due reversible recommendation as `applied by default`, tells the blocked errands,
  and closes a decision whose plan is built, shipped, done or retired with a pointer to the plan. The daily
  `nornir-job-decision-sweep.sh` runs it.
- `decision.sh head` shows at most five open decisions across the fleet, ranked: blocks a worker, security, money,
  then age. `saga-session-start.sh` asks for five.
- `decision.sh digest` sends one Telegram message a day (through `bin/notify/send.sh --ask`) with the top five and
  a take-recommendation button each; a marker keeps it to one a day. New decisions no longer message on their own.
- `nornir-job-decision-digest.sh` and `nornir-job-decision-sweep.sh` ship as cron rows in the example schedule.
- `docs/features/decisions-ledger.md` documents the default, date, sweep, digest and head cap.

## Proof

- `bash bin/agents/tests/test_decision.sh` — a default date is recorded; `--reversible` is refused on money/secret;
  a due reversible decision applies by default and reaches its blocked errand; a non-reversible, future or
  sensitive one stays open; a plan that is retired closes its decision with a pointer; the head caps at five and
  ranks blocks, security, money then age; the digest sends one message a day with buttons and a new ask sends
  nothing.
- Gate: `bin/gates/checks.d/9150-decision-ledger.sh` runs the test.

## CHANGE LOG

- 2026-12-15 — fix-plan-447: written. Why: plan 447 (his queue stays short: every decision has a default and a
  date). Source: plan 447 and the problem register rows P-0047, P-0048, P-0053, P-0055, P-0079, P-0086, P-0111,
  P-0115.
