## forge · unversioned · 2026-12-14 — a bare model id and `harness: default` reach pi in pi's form

### Why

The third judge round on #1193 proved two configs that still handed pi a model in the wrong form:

- A bare model id (`sindri: opus`, or `{ model: opus }`) seated `--harness pi --model opus/`.
  `harness_model()` in `bin/fleet/agents-config.sh` built `<provider>/<short>` even when there was no `/`.
- `{ model: openrouter/x-ai/grok, harness: default }` seated pi, because `rework-spawn.sh` reads `default` as
  no choice, but the explicit branch formatted the model for the harness `default`, so pi's provider rename
  (`openrouter` to `orouter`) was skipped.

### Now

- `harness_model()` returns a bare id unchanged: a model with no provider has nothing to rename.
- `get <agent> model --explicit` reads a row's `harness: default` as no choice, the same as `rework-spawn.sh`,
  so the caller's `--harness` decides the form.
- Two new `test_rework_spawn.sh` cases: `sindri: opus` seats `--model opus` (never `opus/`), and
  `harness: default` with a pi provider rename seats `--harness pi --model orouter/x-ai/grok`.

### Verified

`bash bin/forge/tests/test_rework_spawn.sh`: 71 passed, 0 failed. Against the previous `agents-config.sh`, the two
new cases fail (69 passed, 2 failed), so they test the fix itself.

After merging `main` (which appended the plan-407 rework-ceiling cases to the same test file; both blocks are kept):
`bash bin/forge/tests/test_rework_spawn.sh`: 74 passed, 0 failed. `bash bin/forge/tests/test_judge_merge.sh`:
138 passed, 0 failed.

### Files

- `bin/fleet/agents-config.sh`
- `bin/forge/tests/test_rework_spawn.sh`
