# The private-scan sweep closes a seat by its errand's record, not by herdr's `done`

**Date:** 2026-12-04 · **Component:** time (the private-scan sweep)

## What was wrong

The first repair of the sweep's guard (`2026-12-03-the-private-scan-guard-could-not-see-its-own-seat.md`) closed any
seat that herdr reported `done`. herdr's `done` means the agent ended its **turn**, not its work: a live pi in a
working tree reports `done` between turns, and `bin/seat/herdr-agents.py` counts `done` as live. A seat whose errand
stopped at `needs-decision` (the 2026-11-18 errand did) would have been closed at the next sweep. The guard also
matched only `cwd`, so a seat that cd'd inside its worktree was missed, and every other state held the sweep for ever
without saying why.

## The change

`seat_lives()` in `bin/time/nornir-job-private-scan.sh` now reads seats through `herdr-agents.py --json` and matches the
foreground cwd or the cwd. A `working` seat holds. Otherwise the errand's record decides: a terminal record hands
the seat to `bin/seat/seat-reap.sh private-scan` (the one closer; if it keeps the seat, the sweep holds), and
`needs-decision` or any unfinished record is kept. Every keep and close is printed.

## Proof

`bin/time/tests/test_private_scan_exit.sh`: 26 passed, 0 failed. Against the previous `seat_lives()`, 9 of the 26 fail.
