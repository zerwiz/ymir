## ward · unversioned · 2026-12-14 — a panel that found trouble is not a failed unit

`trouble-panel.service` exited 1 whenever it found trouble, systemd marked the unit failed, and the `house-units`
contract reported that as one more red: the alarm fed itself.

### What changed

- `bin/ward/trouble.sh check` takes `--report`: a reading that found trouble exits 0. The unit passes it. Without the
  flag the exit code is as before, and a run that cannot read still fails.

Test: `bin/ward/tests/test_trouble.sh` (the first new case fails on the code before this change).
