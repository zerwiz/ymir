# The update seats the arm first and waits for units to settle

**Date:** 2026-12-12 · **Component:** engine · **Found by:** two rolled-back updates on the heart, 2026-12-12

## What broke

`bin/engine/runtime-deploy.sh` restarted every unit in one loop, slept 6 s, and judged each unit once. A unit still
`activating` or `auto-restart` at that moment was FAIL, and the whole move was rolled back to the previous pin.

The arm units (`ymir-arm`, `ymir-syn-watch`) need more than 6 s to seat. Units that need a held arm (`ymir-canary`,
`ratatoskr-relay --require-arm`) started in the same pass, found no arm, and were still settling when judged. Two real
updates were rolled back this way.

## The fix

- **Arm first.** The arm units in the restart list restart first. On a seat that has an arm unit installed, the update
  then asks the pin's `bin/voice/rodd-arm.sh who` until the arm is held (exit 0: a lease with a live holder), for up to
  90 s (`YMIR_RUNTIME_ARM_WAIT`). Then the other units restart. A seat with no arm unit skips the wait. When no arm is
  held by the deadline, the update says `WARN` and goes on; the units are judged on their own.
- **Judge after polling.** The 6 s wait stays as the floor, so a unit that crashes at once is still seen. After it,
  units are polled every 2 s until none is `activating`, `deactivating`, `reloading` or `auto-restart`, or until 60 s
  have passed (`YMIR_RUNTIME_SETTLE_SECONDS`). Only then is each unit judged. The state table is unchanged.
- The rollback restarts in the same order.

`ymir-arm` keeps `restart: false` in the register, so an update does not restart it. It is only in the arm list for
seats that add it by `YMIR_RUNTIME_UNITS`, and its presence marks a seat that seats an arm.

## The test

`bin/engine/tests/test_runtime_deploy_arm_first.sh`, with a stand-in `systemctl` and a stand-in arm door:

- a unit still `activating` 10 s after its restart settles, and the move stands;
- the arm unit restarts first, the arm is asked until held, and the other units restart after that;
- a unit that really fails is still FAIL and still rolls back, and the rollback restarts the arm first.

10 of 10 pass. Against main's script, 6 of 10 fail. `test_runtime_deploy_stable.sh` still passes 13 of 13. The gate
`pin-door-arm-first` (`bin/gates/checks.d/0060-pin-door-stable.sh`) runs the new test.

## CHANGE LOG

- 2026-12-12 — written with the fix.
