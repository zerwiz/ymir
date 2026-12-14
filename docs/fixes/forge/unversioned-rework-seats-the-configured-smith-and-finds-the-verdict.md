## forge · unversioned · 2026-12-14 — a rework runs on the configured smith and finds its verdict

### Why

`bin/forge/rework-spawn.sh` seated every rework on pi whatever `config/agents.yaml` said. It read a verdict only from a
`pr-…-review.md` report, so a judge seated from an errand's own done (`<errand>-review.md`) read as "no verdict".
Items handed in by the caller were ignored when no report stood on this shelf.

### Now

- The harness and model are `sindri`'s from `config/agents.yaml`; with none set, pi as before.
- A report whose `judged-head` is the pull request's head is found under any review name.
- `YMIR_REWORK_ITEMS` is enough to seat a rework.

### Verified

`bash bin/forge/tests/test_rework_spawn.sh`: 61 passed. `bash bin/forge/tests/test_judge_merge.sh`: 118 passed.

### Files

- `bin/forge/rework-spawn.sh`
- `bin/forge/tests/test_rework_spawn.sh`
