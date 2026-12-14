# 2026-12-14 — one read-only seat report (plan 334, phase A)

A page about the fleet had no one door to ask a seat what it was doing. `bin/fleet/seat-report.sh --json` prints the
pin and how far it is behind `origin/main`, the cron rows with the invalid count, the wake queue, live errands and
branches on no remote. Each field carries `measured_at`; what cannot be measured says `unknown`. No address leaves.

Test: `bin/fleet/tests/test_seat_report.sh`.

## CHANGE LOG

- 2026-12-14 — written with the change.
