# The wards read the desk's real switch

**Date:** 2026-12-14 · **Component:** ward · **Found by:** plan 404 (what the operator switched off is not a fault)

## What broke

The desk (`gimle-svc stop NAME`) records a switched-off service as a mark in `~/.local/state/gimle/switched-off/`.
Two wards did not read it. The box watch's memory ledger read only `BOX_OFF` and `<home>/state/desk-switches.json`,
a file nothing writes, so a service switched off at the desk still rang for its budget. The security audit read no
switch at all, so a public address switched off on purpose was reported as "not answering".

## The fix

`bin/ward/desk_switch.py` is the one reader. It takes the desk's marks, and the operator's service list to learn each
name's units, containers and address. It still reads `desk-switches.json`. The box watch ledger and the security
audit use it. A switched-off address that still answers without a login is still CRITICAL.

## Test

`bin/ward/tests/test_box_ledger.sh` (a unit of a service switched off at the desk never rings) and
`bin/ward/tests/test_door_ward.py` (the audit).
