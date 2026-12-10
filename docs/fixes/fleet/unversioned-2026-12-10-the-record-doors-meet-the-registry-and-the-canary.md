## fleet · unversioned · 2026-12-10 — the record doors meet the registry and the canary on one branch

PR #1023 (the record doors, carrying #1031's token ward) was approved, then conflicted with main once #1025 (the
derived registry and agent links) and #1033 (the canary) landed. All three touched the same lines, each only adding.

### What changed

- `bin/engine/autoboot-lib.sh`: the `forge` role owes both `door-ward` (this branch) and `nornir` (main).
- `bin/fleet/fleet-ensure.sh`: `ensure` restarts stale units and publishes the heart's doors (this branch), then raises
  the canary (main).
- `bin/seat/valknut-load.sh`: `--seal` (this branch) stands beside `--check-agents` and `--link-agents` (main), in the
  mode list, the flag parser and the help line. `usage` prints the whole header, now two lines longer.

### Proof

`test_ext_home_pinned.py`, `test_agent_links.py`, `test_valknut_worktree_seal.sh`,
`test_fleet_ensure_record_doors.sh` and `test_arm_where_helm.py` pass on the merged tree, and
`valknut-load.sh --help` prints through its exit line.

## CHANGE LOG

- 2026-12-10 — written by the heart's PR loop (forseti), merging main into PR #1023.
