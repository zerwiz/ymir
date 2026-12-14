## forge · unversioned · 2026-12-14 — a rework reads only the explicit sindri row

### Why

The rework smith read `agents-config.sh get`'s resolved values, so derived defaults (`default_model`, the
online/local harness rule) looked like the operator's choice: an empty config seated the rework on opencode with
no model, and a `pi` row with no model passed `--model /`.

### Now

- `agents-config.sh get <agent> <key> --explicit` prints only the named row's own value.
- `rework-spawn.sh` reads `sindri`'s explicit harness and model, falls back to `--harness pi` with no `--model`,
  and drops an empty or `/` model.
- The rework tests point `YMIR_STATE_DIR` at their temp dir, so `agents-config.sh` never serves the live resolved cache.

### Verified

`bash bin/forge/tests/test_rework_spawn.sh`: 66 passed. `bash bin/forge/tests/test_judge_merge.sh`: 118 passed.
`bash bin/gates/guards.sh --base origin/main`: PASS for the touched files.

### Files

- `bin/fleet/agents-config.sh`
- `bin/forge/rework-spawn.sh`
- `bin/forge/tests/test_rework_spawn.sh`
