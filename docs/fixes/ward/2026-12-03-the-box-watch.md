# The box watch: the machine's own pressure is watched

## What went wrong

A dev box forked about 1,400 processes a second for hours, with load 16 to 20 and 72 GB of swap. The trouble
panel reads the house (pin, errands, questions, disk), not the machine's pressure, so nothing spoke until new
shells failed to open.

## What changed

`bin/ward/box-watch.py`, every minute from the `box-watch` timer (config/units.yaml, every role): fork rate,
load, swap, a process hot for minutes, an orphan whose terminal session ended, free disk. A red signal goes once
through `bin/notify/send.sh` (HIGH), naming the culprit and its stop command; it never kills, and never names a
desktop or session unit in a stop line. Lines in `<home>/config/box-watch.env` (template
`config/box-watch.env.example`). Feature page: `docs/features/the-box-watch.md`.

The pre-tool self-match check (same day) now skips heredoc bodies: a note that quotes a bad wait is data.

## Proof

`bin/ward/tests/test_box_watch.sh`, gate `box-watch`. Run live on the dev box it named the arm's handoff sweep as
the storm's cgroup and, minutes later, a helper shell waiting on its own pattern (`seat-many.sh`).

## CHANGE LOG

- 2026-12-03 — written with the watch.
