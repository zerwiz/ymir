# Routine upkeep

A template. Copy it into your own home and fill in each `<…>`.

## When to use

The weekly and monthly care of a home.

## Before you start

- The house clock is running: `bin/time/nornir-cron-start.sh --status`.

## Steps

1. Read the health report: `bin/agents/eir-doctor.sh`.
2. Update the runtime when it is behind: `bin/agents/groa-update.sh`.
3. Keep the home current with `bin/vault/home-sync.sh`: `begin` before an edit, `ship` after it.
4. Remove stale worktrees: `ymir projects reap <id>`.

## Check it worked

- Nothing is red without a named next step.
- The disk keeps the free space your machine needs: `<size>`.

## If it fails

- A job failed: read its row in the clock's log, fix it, then run it once by hand.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
