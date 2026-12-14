## forge · unversioned · 2026-12-14 — the rework's sindri model is formatted for the harness it seats

### Why

`agents-config.sh get sindri model --explicit` formatted the model for the DERIVED harness (opencode when the row
names none), while `rework-spawn.sh` falls back to `--harness pi`. A model-only sindri row, or the string form
`sindri: <id>`, with a pi provider rename (`harness.providers.openrouter.pi: orouter`) seated
`--harness pi --model openrouter/x-ai/grok` instead of pi's `orouter/x-ai/grok`.

### Now

- `get <agent> model --explicit --harness <h>` formats the model for the harness actually seated: the row's own
  harness, else `<h>` (the caller's fallback), else the derived one.
- `rework-spawn.sh` settles the harness first, then asks for the model with `--harness "$HARNESS"`.
- `test_rework_spawn.sh` covers a model-only row and the string form (both seat `--harness pi --model
  orouter/x-ai/grok`) and an opencode row that keeps the provider's own name.

### Verified

`bash bin/forge/tests/test_rework_spawn.sh`: 69 passed. `bash bin/forge/tests/test_judge_merge.sh`: 118 passed.
`bash bin/gates/guards.sh --base origin/main`: PASS for the touched files (one inherited finding on main).

### Files

- `bin/fleet/agents-config.sh`
- `bin/forge/rework-spawn.sh`
- `bin/forge/tests/test_rework_spawn.sh`
