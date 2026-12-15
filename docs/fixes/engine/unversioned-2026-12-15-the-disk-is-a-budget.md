## engine · unversioned · 2026-12-15 — the disk is a budget: no build keeps a private target

### Why
Nothing gave a build a disk budget. Four disks filled in two days from the same causes (P-0045, P-0091, P-0143,
P-0173, P-0190, P-0193): a per-errand cargo target under `~/.cache` that nothing reaped (one machine +47 GiB a day;
another 90 MB free of 468 GB), per-worktree Rust targets of a client project, 15-25 GB each, and the only warning a growth-rate alarm
that fires after the damage. Deleting a target by hand fixed nothing: `~/.cache/vsweep-target` regrew to 15 GB within
four hours. The fix has to be the class — one shared capped target, a floor a build refuses under, and a reaper on
the schedule.

### What changed
- `bin/engine/build-cache.sh` (new door): `env`/`env-pairs` (one shared target per project), `target`, `check`
  (refuses under the floor and says why), `reap` (least recently used first, never a target touched inside
  `min_age_min`, never one a live process stands in), `status`, `limits`, `tmp-max-gb`.
- `config/builds.yaml` (new, the one documented default, RULES/07): `cache_root` 40 GiB cap, 25 GiB floor,
  30 min freshness guard, the legacy per-worktree cargo globs, the temp size cap. Overridden by
  `<home>/config/builds.yaml` and by `YMIR_BUILD_*` env.
- `bin/engine/build-cache-reap.sh` (new Nornir row, `@hourly:41`): reaps under the cap and wakes the helm once an
  hour while the cache's filesystem is still under the build floor.
- `bin/agents/build-nice.sh` (the build DOOR): refuses under the floor (exit 3, naming the numbers) before running
  anything, and exports the shared `CARGO_TARGET_DIR`; `YMIR_BUILD_NICE_DRY=1` still only prints the line.
- `bin/seat/agent-scope.sh`: a worker's `--ceiling` scope carries the same cache in its environment, so a build a
  worker starts outside the door still writes the shared target, never a private one.
- `bin/forge/tmp_sweep.py` + `bin/forge/housekeeping.sh`: the temp filesystem gets a SIZE cap as well as an age one
  (P-0091's 17 GB of state copies in a 63 GB tmpfs), oldest known scratch first, still never a held path or a
  running errand's.
- Gates: `bin/gates/checks.d/9362-build-budget.sh`, `bin/gates/checks.d/9372-electron-cache.sh`.

### Files
- `bin/engine/build-cache.sh`, `bin/engine/build-cache-reap.sh`, `bin/engine/tests/test_build_budget.sh`
- `config/builds.yaml`, `config/cron.yaml.example`
- `bin/agents/build-nice.sh`, `bin/seat/agent-scope.sh`
- `bin/forge/tmp_sweep.py`, `bin/forge/housekeeping.sh`, `bin/forge/tests/test_tmp_sweep.sh`
- `bin/desktop/electron-lib.sh`, `bin/desktop/tests/test_electron_cache.sh`
- `bin/gates/checks.d/9362-build-budget.sh`, `bin/gates/checks.d/9372-electron-cache.sh`

### Proving it
`bash bin/agents/build-nice.sh -- bash bin/engine/tests/test_build_budget.sh` — a fake build writes 3x the cap and
the reaper lands the cache under it; the door refuses at a floor of 999999 GiB without running its command; two
worktrees of one repo share one target; a fresh and a held target survive.

## CHANGE LOG

- 2026-12-15 — Sindri (errand fix-plan-436), plan 436. Source: the plan's five numbered fixes and P-0045, P-0091,
  P-0143, P-0173, P-0190, P-0193 in the register.
