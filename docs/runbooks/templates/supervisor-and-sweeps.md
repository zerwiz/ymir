# The supervisor and the sweeps

A template. Copy it into your own home and fill in each `<…>`.

## When to use

The clocks that watch the fleet and the public repository need reading.

## Before you start

- The house clock is running.
- The private home is present: the sweeps read the deny list from it.

## Steps

1. Private sweep: `bin/time/nornir-job-private-scan.sh`.
2. Agnostic audit of the public tree: `bin/gates/agnostic-audit.sh tree`.
3. When the supervisor names a stuck worker, read its pane before acting.
4. File each finding as work with an owner.

## Check it worked

- Both sweeps report, and each finding has a next step.

## If it fails

- A finding is never silenced by editing the gate. Fix what it found.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
