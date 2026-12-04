# The house has one event record

**Date:** 2026-12-04 · **Component:** records · **Found by:** plan 395 item 14

## What broke

Scripts logged "this happened" each in its own shape, so nothing could follow the house in order.

## The fix

`bin/records/event.py emit --type T` appends one JSON line (`v`, `seat`, `session`, `seq`, `time`, `type`, `detail`) to
`events.jsonl` on the state shelf. `seq` is taken under a lock, so two writers never share a number; a type is dotted
lower-case words; a detail is one line of at most 300 characters. `check` names a torn line or a `seq` that goes
backwards. OpenTelemetry export is left to a later reader of the same file.

## The test

`bin/records/tests/test_event.sh` (17), including eight concurrent writers.

## Not done

No existing script emits to it yet.

## CHANGE LOG

- 2026-12-04 — written with the fix.
