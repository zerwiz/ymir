# The fleet roads are measured on a clock, and the live proof fakes nothing

**Date:** 2026-12-04 · **Component:** fleet · **Found by:** plan 393, whose live proof was still owed

## What broke

`fleet-status.sh` recorded which road answered only when a person ran it, so the digest's red line could be days old
and a declared seat with no road reached nobody beyond the digest. And the plan's last phase, proof on the hand, the
heart and one dev seat, had no way to be run that said what it had measured and what only a person can prove.

## The fix

- `bin/time/nornir-job-fleet-roads.sh` (every 30 minutes in the cron example) runs the measurement and, when a declared
  seat has no road, tells the arm holder once per distinct fault: the same red line is not repeated, a changed one is,
  and a cleared one resets the memory. A healthy fleet is silent.
- `bin/fleet/live-proof-hand-road.sh` is the run-it-yourself proof. PASS means measured on this seat just now; FAIL
  names the missing road; the letter step is always UNPROVEN and prints the three commands a person runs (draft,
  approve once, send) and what to record. It sends nothing and approves nothing.

## The test

`bin/fleet/tests/test_roads_job.sh` (15): healthy fleet silent, dark seat exits 3 and tells the arm once, same fault not
told twice, changed fault told, cleared fault resets, and the proof fails on a dark seat, never claims the letter, and
prints the commands. A stand-in ssh and invented seats; no network.

## Not done

The live proof on the three real seats (a person's act, ending in a sent letter). The registry's ssh user for the hand
and the phone's sign-in (the operator's). The `door` road is still not measured: no door publishes it. The state
directory is not yet written into the seat's record.

## CHANGE LOG

- 2026-12-04 — written with the fix.
