# The ledger's leak counts instances, and its door answers --help

**Date:** 2026-12-12 · **Component:** ward · **Found by:** the judge of pull request 1058 (rework 1 of 3)

## What broke

The memory ledger's row for a house program is the sum of its processes, and the history the leak signal reads was
keyed on the oldest process's start time alone. A program that gained one instance per session — one worker more, one
session more — therefore looked like a steady rise and rang `leak`, while no single instance had grown.

Four smaller faults travelled with it. `bin/ward/box_ledger.py` ran its report when it was asked for `--help`, which
every entry script under `bin/` must answer. The test's fixtures carried two literal user home paths (Rule 07). A
machine's name stood in the fix note and in the pull request body (Rule 04). The pull request body also named an agent
harness and carried an attribution footer (RULES/53).

## The fix

- `bin/ward/box_ledger.py`: a program's generation is its oldest instance's start time **and** its instance count, so a
  process joining or leaving starts a new history; one instance that keeps growing still rings `leak`. A unit keeps the
  oldest-start rule alone, because its row is the whole cgroup's memory and a worker joining is not a leak.
- `bin/ward/box_ledger.py --help`, and `box-watch.py ledger --help`, say what the ledger records, what it judges and
  where it writes.
- `bin/ward/tests/test_box_ledger.sh`: the fixtures name no user's home (`/opt/…`, as the soak ledger's test already
  does), and the agent fixture is declared in the home's own `config/house-programs.txt`, which also proves that list
  is read before the repository's.
- The ledger's fix note, its feature pages and the pull request body name agent sessions by kind, not by a harness, and
  the measured seat by its shape, not by a machine's name.

## The test

`bin/ward/tests/test_box_ledger.sh` (gate `box-ledger`), all passed, with the new case: a program that gains one
instance a sample, whose sum rises 10 MB each time and whose instances do not grow, is no leak — and the case fails
when the generation is the oldest start alone. `bin/ward/tests/test_box_watch.sh` still passes. The governance checks,
`bin/gates/help-line.py` and `bin/gates/guards.sh --base origin/main` are green.

The record of the ledger itself, and why it exists, is
`docs/fixes/ward/unversioned-2026-12-11-the-box-watch-keeps-a-memory-ledger.md`.

## CHANGE LOG

- 2026-12-12 — written with the rework (rework 1 of 3 on pull request 1058).
