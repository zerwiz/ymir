## apps · unversioned · 2026-12-15 — the sandbox-step test no longer depends on the seat's real role

### Why
`bin/apps/tests/test_sandbox_step.py` failed 3 of 5 on any non-dev seat, because `seat_has_desk()` reads the seat's role and a headless seat skips the window profile.

### What changed
- `make_env` pins `YMIR_DESK_ROLE=dev`, so the test is the same on every seat.
- A new test proves the forge, hand and heart roles yield no sandbox step and a `skip` AppArmor status.

### Proving it
`python3 bin/apps/tests/test_sandbox_step.py` (also with `YMIR_ROLE=hand` in the environment).
