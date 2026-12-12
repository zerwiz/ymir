# The box watch keeps a memory ledger

**Date:** 2026-12-11 · **Component:** ward · **Found by:** plan 409 (the lean house), from the box that choked on
2026-11-14 and the 410 MB empty room of 2026-12-10

## What broke

`bin/ward/box-watch.py` saw the machine's totals: load, swap, forks, hot processes and disk. It kept no memory per
program and no growth over time. A service that grew 20 MB an hour stayed quiet until swap filled. A cgroup is not an
owner either. House processes sit in whatever cgroup started them, for example herdr's, a terminal's or another
tool's, so reading memory by unit misses them.

## The fix

`bin/ward/box_ledger.py`, called by box-watch on every run, samples every `BOX_LEDGER_MINUTES` (default 5). No new
daemon was added.

- **House programs** are matched by command line against `config/house-programs.txt`, with the home's own list read
  first. Each sample records resident memory, swap, CPU seconds and the process count.
- **Every unit and container** records `memory.current`, anonymous memory, `memory.swap.current`, `memory.peak` and
  `cpu.stat`.
- One line per program, unit and container goes to `<home>/state/ward/mem-ledger.jsonl`. The file is append-only, and
  the last week's file is compressed on the first sample of a new ISO week.
- There are four signals: `leak`, `budget`, `idle-burn` and `swap-held`. Each takes its default from plan 409 §4.2,
  and each default can be overridden in `box-watch.env`. Each rings once through box-watch's own red set. A unit,
  container or program named in `BOX_OFF`, or reported off in `<home>/state/desk-switches.json`, is `off`, never red
  (plan 404). A unit that is switched off but still running is said once.
- Budgets are read from `budget:` in `config/units.yaml` and in each installed app's `app.yaml`. None is declared yet,
  so the signal stays quiet until the round in plan 409 §5 sets them.
- `box-watch.py ledger [<name>]` shows the trend and what is red or off.

The signals read a short history in `mem-ledger-state.json`, never the growing ledger. A fault in the ledger is named
on stderr and never silences the rest of the watch. A program's history restarts when its instances change: on a
restart, and on a process joining or leaving. Its row is the sum of its processes, so a sum that grew only because one
more instance joined a session is no leak; the count is part of the generation the history is kept by.

The older soak ledger (`bin/ward/soak-sampler.sh`, plan 286) is untouched. It finds services by unit only, and its
timer is seated on no seat measured on 2026-12-11. Which ledger the Health view reads is left to the Allfather (plan 409
§4.5, one collector).

## The test

`bin/ward/tests/test_box_ledger.sh` (gate `box-ledger`), all passed: it covers each signal, each non-signal (a restart, a fall back, an
agent, a program that gains an instance, an exempt unit, a unit under its budget), the switch, once-only notices, the
rotation and the view.
`bin/ward/tests/test_box_watch.sh` still passes. On the dev client one sample found 24 programs and 99 units or
containers, at 0.14 s of CPU.

## CHANGE LOG

- 2026-12-11 — written with the fix (plan 409 §6 step 1).
- 2026-12-11 — rework of pull request 1058: the leak's generation includes the instance count; the measured seat is named
  by its shape (RULES/04); `box_ledger.py --help` answers.
