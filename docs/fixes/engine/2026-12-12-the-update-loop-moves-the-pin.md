# The update loop moves the pin

**Date:** 2026-12-12 · **Component:** engine · **Found by:** the heart, measured 2026-12-12

## What broke

The update loop drove the wrong release road.

- It staged with `release-build.sh` (`~/ymir-releases/<sha>`) and flipped with `release-flip.sh` (`~/ymir-current`).
- Nothing runs from `~/ymir-current`. Every unit runs from the pin, `~/ymir-runtime`, a link to `release.sh`'s
  `releases/current`. Only `release.sh` moves that link.
- The heart has no `~/ymir-current`, so the loop also read the running release as `unset` on every pass.
- On 2026-12-12 main `534588e7` was proven and flipped, and the pin did not move. It was moved by hand with
  `release.sh build --ref main`, `flip <sha> --no-restart` and `restart`.

## The fix

`bin/engine/update-loop.sh` chooses its road by what the seat has, never by its host name.

- **Pin road:** `~/ymir-runtime` (or `$YMIR_RUNTIME_DIR`) is a link into `release.sh`'s releases
  (`$YMIR_RELEASES`, default `~/.local/share/ymir`). The loop then:
  - reads the running release from the pin;
  - stages with `release.sh build --ref <main sha>`;
  - flips with `release.sh flip <sha>`, which restarts the release's services;
  - rolls back with `release.sh rollback`. The `rollback` verb uses the same road.
- **Old road:** any other seat keeps `release-build.sh`, `release-flip.sh` and `release-health.sh`, unchanged.
- **The desk:** `release.sh flip` does not ask the desk. So on the pin road the loop asks `bin/desk/in-call.sh holder`
  before the flip. While it names anyone, the loop prints `HOLD,desk in a call,…`, exits 4, and flips on a later pass.
  A rollback while the desk is held moves the pin back with `YMIR_RELEASE_RESTART=off`, so no service restarts.
- **The witness on the pin road:** the pin must name the candidate, and no service may have refused its restart in the
  flip's output. `release.sh build` has already proved every app. `release-health.sh` is not used here, because it
  refuses any release outside `~/ymir-releases`. A failed witness rolls back through `release.sh rollback`. So does a
  flip that exits non-zero after it has moved the pin.
- Each pass prints `ROAD,pin|current,<link>`, and `status` names the road.
- The loop's step logs (`ul-build.log`, `ul-flip.log`, …) follow `$TMPDIR` as its proof log already did. A test no
  longer overwrites the real loop's logs.

The proof ledger, the HOLD file and the already-proven logic are unchanged.

## The test

`bin/engine/tests/test_update_loop_pin_road.sh` (gate `update-loop-pin-road`) stubs `release.sh`, `release-build.sh`,
`release-flip.sh`, `release-health.sh` and `in-call.sh`. It has 25 checks, and 15 of them fail against main. The 10 that
pass on main check the old road's behaviour and that nothing flips while the desk is held, which main also never did.
`test_update_loop_proof.sh` now fences `YMIR_RUNTIME_DIR` so it stays an old-road seat on a machine that has a pin.

## Not proven

The real `release.sh build` and `flip` were not run, and no pin was moved or service restarted on any machine.

## CHANGE LOG

- 2026-12-12 — written with the fix.
