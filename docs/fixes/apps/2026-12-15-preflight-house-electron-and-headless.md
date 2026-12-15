## apps · unversioned · 2026-12-15 — preflight accepts the house Electron and skips the window profile on a headless seat

### Why
Plan 446's preflight refused two real updates: bilskirnir/odrerir on a dev seat had no bundled
`node_modules/electron` because they open through the house Electron, and rodd on the headless heart
was refused on the window AppArmor profile it never needs.

### What changed
- `bin/apps/apps.py`: `find_house_electron_bin` accepts the pin's own Electron (`YMIR_RUNTIME_DIR` /
  the recorded pin) when the release bundles none; `seat_has_desk` (dev role) skips the window
  AppArmor/userns checks and reports a clean skip for `apparmor --check` on a headless seat.
- `bin/apps/tests/test_apps_preflight.sh` and `test_sandbox_step.py` cover both cases.

### Proving it
`bash bin/apps/tests/test_apps_preflight.sh` · `python3 bin/apps/tests/test_sandbox_step.py` ·
`python3 bin/apps/tests/test_apps.py`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: house Electron road accepted; headless window profile skipped.
