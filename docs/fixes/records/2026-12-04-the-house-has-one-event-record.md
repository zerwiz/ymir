# The events store carries the session and a sequence

**Date:** 2026-12-04 · **Component:** records · **Found by:** plan 395 item 14

## What broke

The house already has one events store: `bin/records/events.py` (door: `bin/records/events-append.sh`), written by
the cron starter and Garmr into `<state>/events/YYYY-MM-DD.jsonl`. Its rows did not say which session wrote them, and
nothing in a row let a reader put two rows of the same second in the order they were written. Plan 395 item 14 names
both fields.

## The fix

`events.py` adds two fields to every row it writes. `session` comes from `--session`, else `$YMIR_SESSION`, else empty;
it is one line of at most 200 characters. `seq` is taken by the writer, never the caller, under the day file's lock that
the dedupe already holds: it counts up within the day, so two writers never share a number, and a duplicate takes none.
A new `events.py check` names a torn line, a missing field or a `seq` that does not go up; rows written before this
change carry no `seq` and pass.

A first draft of this PR added a second writer, `bin/records/event.py`, with its own `events.jsonl`. The judge found the
twin, and it is gone: a reader uses `events-append.sh` to write and `events-tail.sh` / `events-search.sh` to read.

## The test

`bin/records/tests/test_events_seq.sh` (12), including eight concurrent writers; `tests/test_events_store.sh` now
expects the session and the seq on a row.

## Not done

No caller passes a session yet; the cron starter and Garmr write an empty one.

## CHANGE LOG

- 2026-12-04 — written with the fix.
- 2026-12-05 — the second writer `event.py` was folded into `events.py` (judge, head 8debd3235). The note keeps its file name; its title and text now describe the store.
