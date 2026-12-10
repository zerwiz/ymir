# A unit whose script moved is named and re-rendered

**Date:** 2026-12-10 · **Component:** fleet (plan 405, F1)

## What was wrong

A seat's `mcp-gateway.service` still ran `bin/mcp-gateway.sh` after the script moved to `bin/bridge/`. It
restarted 2881 times with status 127, and nothing reported it, because the unit was enabled and "activating".

## The fix

`bin/fleet/fleet-ensure.sh stale [--fix]` reads the ExecStart of every owned unit (`%h` expanded) and names a unit
STALE when a path in it no longer exists. `--fix` re-renders an owed unit from its template, runs `daemon-reload`,
`reset-failed` and `restart`, and checks again. `ensure` notes the stale units before it re-renders, and resets and
restarts them after the raise. `status` shows the rows. A stale unit that no role owes is left to the existing purge.

## Proof

`bin/fleet/tests/test_fleet_ensure_record_doors.sh` (step 2), made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
