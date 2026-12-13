# The arm sweeps the handoff shelves when one moves, else once a minute

- **When:** 2026-12-13
- **Component:** runtime (`src/ymir_runtime/watch.py`, unit `ymir-syn-watch`)

## Symptom

`ymir-syn-watch` held 11–17 % of a core. The arm's own Python used little; the CPU went to its child
`eindri-handoff.sh sweep`.

## Cause

The arm ran the sweep on every 5 s poll. Over a full state directory (about 475 seat records and 700 reports) an
ordinary sweep took about 1.3 s and 1 s of CPU, with nothing to deliver. The longer pass that was measured at 7.5 s is
the one that also asks the slow questions (liveness and the PR seal); those were already held to once a minute.

## Fix

The arm sweeps on the next cycle when the report, question or delivery shelf has a new mtime, and otherwise once every
`EINDRI_SLOW_SWEEP_SECONDS` (60; 0 keeps a sweep on every cycle). The mark is `.arm.handoff-swept` in the state
directory. A failed sweep is asked again on the next cycle. What the sweep delivers is unchanged.

A filed report or question still becomes a wake on the next cycle. A seat that finished **without filing anything**
moves no shelf, so it is now found within a minute instead of within seconds.

## Measured

On one machine, each figure from the unit's cgroup CPU time over 10 minutes.

| What ran | CPU | Share of a core |
|---|---|---|
| The live arm, before the fix (`CPUUsageNSec`) | 101.9 CPU-s | 17.0 % |
| Side by side, the sweep on every cycle (90 sweeps) | 89.7 CPU-s | 14.9 % |
| Side by side, the gated sweep (11 sweeps) | 10.5 CPU-s | 1.7 % |

The two side-by-side rows are transient units running only the sweep loop, each over its own copy of the state
directory, without the liveness and PR seal doors and with no new reports arriving. They are not the whole arm. The
live arm has **not** been measured after the fix: it runs from the pin, so that waits for the merge and a new release.

## Tests

`src/ymir_runtime/tests/test_handoff_gate.py`: two quiet cycles sweep once; a new report or question sweeps on the next
cycle; the minute's sweep is not pushed back by early ones; a failed sweep is retried; a floor of 0 sweeps every cycle.

## To take effect

Restart `ymir-syn-watch.service` after the pin moves.
