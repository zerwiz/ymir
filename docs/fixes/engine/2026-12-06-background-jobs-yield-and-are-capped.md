# Background jobs yield and are capped

**Date:** 2026-12-06 · **Component:** engine · **Found by:** box-watch on the heart, and the operator: "can we make this not spike?"

## What broke

- `desk-failsafe` (one pass a minute) costs about a second of CPU. box-watch sampled it mid-pass and called it
  "110% of a core". Its last step, `telegram-transport.sh release`, answers 3 when a live holder has the
  transport ("refused, never stolen"), so the unit read **failed** every minute.
- The update loop's proof run (`ymir-update-loop.service`) ran the whole gate suite at full speed: 466% of a
  core and load past 10 on an 8-core heart.

## The fix

- `config/units.yaml` desk-failsafe: `Nice=10`, `CPUWeight=20`, `CPUQuota=50%`, `IOSchedulingClass=idle`,
  `SuccessExitStatus=3`.
- `bin/engine/update-loop.sh` unit: `Nice=15`, `CPUWeight=10`, `CPUQuota` from `YMIR_UPDATE_CPU_QUOTA`
  (default `200%`, two cores), `IOSchedulingClass=idle`. A proof takes longer; the box stays usable.
- Test: `bin/engine/tests/test_background_units_yield.sh`.
