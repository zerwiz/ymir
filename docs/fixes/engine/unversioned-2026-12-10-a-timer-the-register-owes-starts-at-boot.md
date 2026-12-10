## engine · unversioned · 2026-12-10 — a timer the register owes starts at boot

On 2026-12-10 the heart rebooted at 04:00 and `review-watch.timer` did not come back. It had been started but never
enabled, so nothing swept the judges' verdicts all day, and approved, green pull requests waited for a person.
`bin/engine/units.py` wrote the timer file and never asked whether it was enabled.

### What changed

- `units.sh write` collects every timer the register owes this machine, rendered or adopted. One that reads
  `disabled` is enabled and started (`systemctl --user enable --now`), and the run prints an `enabled` row naming it.
- A deliberate off is `systemctl --user mask <timer>`, which reads `masked` and is left alone.
- `YMIR_UNITS_SYSTEMCTL` names a stand-in for tests.

### Proof

`bash bin/engine/tests/test_units.sh`: 56 passed. With a stand-in `systemctl`, a disabled `review-watch.timer` is
enabled and started, a masked `queue-warden.timer` is left off, and the run names the timer it enabled.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Implement this".
