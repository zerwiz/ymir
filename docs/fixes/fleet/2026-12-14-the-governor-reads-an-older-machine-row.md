# The governor reads a machine row from an older release

**Component:** fleet · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder), right after #1174 went live

## What was wrong

With #1174 (the adaptive governor) live on one seat, `bin/fleet/governor.sh check` crashed with `KeyError: 'free_cores'`
in `bin/fleet/room.py` `best_elsewhere()`. The fleet document still held machine rows written by seats on an older
release, and those rows carry no `free_cores` (and no `heavy_state`). A crashing governor holds no machine and names
none, so every new worker on that seat met a traceback instead of a verdict.

## What changed

`best_elsewhere()` and the places that print or carry a row read those fields with `.get()`. A row from an older
release (no `free_cores`) is **unknown**: its 'room' was a fixed worker count, not a measurement, so it is never picked
as the machine to go to, the machine table shows it as `unknown (an older release: not measured)`, and when no measured
machine has room the governor names those hosts as not counted. No verdict changes for a row that carries the fields.

## Proof

`bin/fleet/tests/test_room_governor.sh` case 7: an older row (no `free_cores`, no `heavy_state`) beside a new one picks
the new one and never raises. Case 8: an older row alone is never picked and is named unknown (the judge's item on
#1186 at c18f4bc). With main's `room.py` the suite reads 44 passed, 3 failed; on this one, 47 passed (re-run at `42faa66fa`).

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder).
- **2026-12-14** — the judge's item on #1186 (c18f4bc): an older release's row is unknown, never picked as room.
- **2026-12-14** — the heart's PR loop, for the judge's item on #1189 (42faa66fa): the Proof counts are re-run.
