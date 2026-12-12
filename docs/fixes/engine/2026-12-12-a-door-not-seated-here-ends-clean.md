# A warden door that is not seated here ends clean

**Date:** 2026-12-12 · **Component:** engine · **Found by:** the heart's failed-unit list. `ship-watch` and
`issue-watch` read `failed` on every pass.

## What broke

A warden door (`issue-watch`, `ship-watch`, `pr-watch`, `review-watch`, `review-seat`) runs only where the
machine's `wardens.yaml` names it. Anywhere else, `warden_require_door` refuses, and the door exits 78
(`WARDEN_RC_NOT_HERE`): the door is not seated on this machine. That is the intended, honest answer. But the units
the register renders for these doors did not count 78 as success, so systemd marked them `failed` on every timer tick.
That buried real failures in the failed list and the trouble panel.

## The fix

Each of the five doors' entries in `.agents/config/units.yaml` carries `extra: ["SuccessExitStatus=78"]`. A door that
is off on a machine now ends clean. Any other non-zero exit is still a failure.

## Test

`bin/engine/tests/test_units.sh` renders each door's service and requires `SuccessExitStatus=78`: 63 of 63 pass,
and without the register change 5 fail.
