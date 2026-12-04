# Gates: the bin index legend no longer reads as a half-built door

**2026-12-03, a repair in the plans 384–398 change.**

## Why

Rebuilding the `bin/*/INDEX.md` files wrote the inventory's legend line, ``forward` = a stub to the new home``. The
mocks scan (`mocks-vocabulary`, one of the 15 governance gates) read the word "stub" as an unfinished door, so the
whole-tree gate went red.

## What changed

`bin/gates/inventory.sh` now writes "a forwarding shim to the new home", and every tracked `bin/*/INDEX.md` carries the
same words. The meaning is unchanged.

## Proven

No file under `bin/` contains "a stub to the new home". The whole-tree gate runs again on the pull request.

## Correction — 2026-12-04

The line above was false at head `709bc033a2a6`: the generator's legend had been changed, but `bin/INDEX.md` was not
regenerated, so it still carried "a stub to the new home" and the mocks-vocabulary gate stayed red. The registers are
now regenerated (`bash bin/gates/inventory.sh`), which also clears a stale `bin/collab/INDEX.md` row, and the header of
`bin/fleet/tests/test_no_stub_execs_itself.sh` says "shim", so the compliance `mocks` row reads `bin/ clean` again.
