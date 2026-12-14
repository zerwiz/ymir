# A held governor check keeps its unmeasured limits

**Component:** fleet · **Date:** 2026-12-14 · **By:** errand rework-1189-dce93c3

## What was wrong

`bin/fleet/room.py`, in `check`, stored the older-release host names under `unmeasured`. That key already held the
limits this machine could not measure (`load`, `heat`, `memory`). On a held machine the JSON lost them.

## What changed

The host names moved to their own key, `unmeasured_hosts`. `unmeasured` has one meaning again. The printed lines are
unchanged.

## Proof

`bin/fleet/tests/test_room_governor.sh` case 9: a held check with no heat reading reports `unmeasured` as `["heat"]`.
It failed before the change (46 passed, 1 failed) and passes after it (47 passed).

## CHANGE LOG

- **2026-12-14** — errand rework-1189-dce93c3: written for the judge's item 1 on #1189 at dce93c3.
