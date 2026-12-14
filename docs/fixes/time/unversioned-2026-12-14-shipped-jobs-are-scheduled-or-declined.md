# A job that ships is scheduled in the home, or declined by name

## What was wrong

The home's `config/cron.yaml` replaces the shipped schedule whole (`bin/time/nornir-cron-start.sh`), and nothing
compared the two. A row added to `.agents/config/cron.yaml.example` reached fresh installs only: 27 built jobs ran
nowhere on an existing fleet. Scheduling them showed three more faults:

- `bin/records/well-write.sh flush` retried a duplicate for ever: the well's gate answers 3 ("not stored") and the
  flush read that as an outage, so the queue never emptied.
- `bin/records/grade.sh <shelf>` died with exit 141 on a shelf of over 300 documents (`head` closed the pipe).
- `bin/records/sessions.sh` reported a heart with no database as a failure on every seat.

## What was built

- `bin/time/cron-rows.sh check | seat` — names, or appends, every shipped row the home neither schedules nor declines
  (`# declined: <command> — <why>`). Migration `0027-shipped-cron-rows.sh` seats them once in an existing home.
- `bin/gates/guards/cron-guard.sh` now also fails on an owed row, judged against what `origin/main` ships.
- `veil.sh sweep` and `well-write.sh flush` carry no role gate: a forge seats an arm holder and writes the well too.
- Rows for three watchers nothing called: Skírnir's escalation timer, `crash-sense.sh`, `browser-watch.sh`.
- The flush settles a refused write; `grade.sh` no longer breaks its pipe; a heart with no sessions database exits
  78, which the clock logs as a skip.

## Proof

- `bash bin/time/tests/test_cron_rows.sh` → PASS.
- `bash bin/records/tests/test_living_well.sh` → 20 passed.
- `python3 -m unittest ymir_runtime.tests.test_sessions_scan` → 28 ok.

## CHANGE LOG

- 2026-12-14 — wire-the-unwired: written.
