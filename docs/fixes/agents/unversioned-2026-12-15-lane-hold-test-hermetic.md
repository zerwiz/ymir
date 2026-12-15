## agents · unversioned · 2026-12-15 — the lane-hold test isolates its environment and stubs pi

`bin/agents/tests/test_lane_hold.sh` inherited seat overrides (`BROKK_CONFIG_OVERRIDE` etc.) and relied on a real `pi` on `PATH`. On CI it failed on a missing `pi`; in a seat it failed on the split-house refusal.

### What changed

- The test unsets the seat override variables and places its stub `pi` in the fixture `bin/` on `PATH`.

Test: run with `env -i PATH="$PATH" HOME=/tmp/cihome ...` and with the seat's overrides set: 30 ok / 0 fail.
