## runtime · unversioned · 2026-12-15 — the power-cap boot unit runs a root-owned copy and the public docs name no machine

### Files
- *(none named)*

## What changed and why (#1283 rework items, in the 2026-12-15 batch)

- `bin/fleet/power-cap.sh`: the boot unit ran a path in the user's home as root (LPE). `install` now prints one
  `install-root` sudo line; `install-root` copies the door to `/usr/local/lib/ymir/power-cap.sh` (root:root 0755)
  and writes the PL1/PL2 values as numbers into the root-owned unit (`Environment=POWER_CAP_PL1_W=…`), and `want()`
  reads those first. The unit no longer names a home path or a machine.
- Public docs: host name and CPU model removed from the fleet and eir fix notes, the feature page and the catalogue.
- Proof: `bin/fleet/tests/test_power_cap.sh` 26 passed, 0 failed (the unit checks: root-owned door, numeric values,
  no home path, no machine).
