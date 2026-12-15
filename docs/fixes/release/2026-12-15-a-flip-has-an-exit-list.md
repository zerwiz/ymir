# A flip has an exit list

**Date:** 2026-12-15 · **Component:** release · **Plan:** 435 (P-0116, P-0105 fleet row)

## What broke

A flip moves one link (`~/ymir-runtime` → `releases/<sha>`). Every process that started before the move keeps
the release it started in. On 2026-12-14 the old release's Nornir scheduler loop kept running beside the new one
for 25 minutes, and the old loop's fleet jobs drove 704 new processes a second.

## The fix

`bin/engine/flip-settle.sh` reads every process and systemd unit whose working directory, command line,
environment or cgroup names a release other than the new pin. A unit in the register is restarted from the pin; a
Nornir scheduler loop is stopped and the pin's loop is started; anything else is named and the door exits non-zero.
An open Electron window is the one deliberate skip: a window keeps the release it started from.

`bin/engine/runtime-deploy.sh` ends with `flip-settle.sh`, and `release.sh flip` runs it after the service restart.
A leftovers is now a red flip, not a quiet night.

## Test

`bin/engine/tests/test_flip_settle.sh` (gate `flip-settle`): a registered service and a scheduler loop settle, a
process outside the register makes the flip red, a desktop window is a skip, a clean table exits 0. 8 passed.

## CHANGE LOG

- 2026-12-15 — written with the fix.
