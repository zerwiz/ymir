# Fix: alarms are one line per kind, small idle work is not HIGH, and a stale alarm is filed

**Date:** 2026-12-14 · **Component:** ward

## What was wrong

The operator's page listed well over a hundred loud alarms, one line each, mostly the box watch repeating itself on
every machine. Work idling at a fraction of a core was HIGH. An alarm nobody answered stayed where it was.

## What changed

- `bin/ward/alarms.py` (new): `list` groups the last day's loud Runes by machine, kind and level, and leaves out what
  the operator acknowledged or silenced. Every alarm stays inside its line. `show <id>` prints the alarms of one line.
- `list` puts idle-burn under `ALARM_IDLE_HIGH_PCT` percent of a core (5) in a quiet list, not among the loud ones.
- `route` files a problem-register row for a line nobody acted on in an hour (at most 8 a run), then wakes the arm
  holder once. It does not file a line again while its row is open.
- `bin/time/nornir-job-alarm-route.sh` runs `route` every 15 minutes (`config/cron.yaml.example`).
- The box watch writes idle-burn under `BOX_IDLE_HIGH_PCT` (5) as MEDIUM.

## Proof

`python3 bin/ward/tests/test_alarms.py`. On one reading of a live day's Runes: 135 alarms, shown before as 135 single
loud lines (the page rose to 138 and 139 at later readings); after, 62 loud lines standing for 120 alarms and 15 quiet
ones. The set of alarm keys was the same before and after.

## On the heart

Add the schedule row to the home's `config/cron.yaml`. Needs the problem register (`bin/records/problem.sh`).
