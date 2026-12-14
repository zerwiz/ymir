# The governor reads a machine row from an older release

**Component:** fleet · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder), right after #1174 went live

## What was wrong

With #1174 (the adaptive governor) live on one seat, `bin/fleet/governor.sh check` crashed with `KeyError: 'free_cores'`
in `bin/fleet/room.py` `best_elsewhere()`. The fleet document still held machine rows written by seats on an older
release, and those rows carry no `free_cores` (and no `heavy_state`). A crashing governor holds no machine and names
none, so every new worker on that seat met a traceback instead of a verdict.

## What changed

`best_elsewhere()` and the two places that print or carry a row read those fields with `.get()`. A row with no
`heavy_state` falls back to its `state`, and a row with no `free_cores` sorts as having none. No verdict changes for a
row that carries the fields.

## Proof

`bin/fleet/tests/test_room_governor.sh` case 7: an older row (no `free_cores`, no `heavy_state`) beside a new one picks
the new one and never raises. It fails on the old `room.py` (44 passed, 1 failed) and passes on this one (45 passed).

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder).
