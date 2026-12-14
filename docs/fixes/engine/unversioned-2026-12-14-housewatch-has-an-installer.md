## engine · unversioned · 2026-12-14 — housewatch has an installer

`bin/time/housewatch.sh` had no installer anywhere: the register only "adopted" a unit nothing wrote, so a fresh seat
had no unit or timer and the trouble panel's guardian signal stayed red.

### What changed

- `.agents/config/units.yaml`: `housewatch` is rendered by the register, with a 5-minute timer, on every role.
- `bin/time/housewatch.sh --report` (the timer's run) exits 0 when a surface is down: that surface already raises its
  own notice, and a unit left `failed` would be a second alarm for it.

Test: `bin/engine/tests/test_units.sh` (two new cases, both fail on the code before).
