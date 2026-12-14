## forge · unversioned · 2026-12-14 — a rework runs on the configured smith and finds its verdict

### Why

`bin/forge/rework-spawn.sh` seated every rework on pi whatever `config/agents.yaml` said. It read a verdict only from a
`pr-…-review.md` report, so a judge seated from an errand's own done (`<errand>-review.md`) read as "no verdict".
Items handed in by the caller were ignored when no report stood on this shelf.

### Now

- The harness and model are `sindri`'s own row in `config/agents.yaml`, read explicitly (`agents-config.sh get --explicit`) so a derived default is never mistaken for the operator's choice; with none set, `--harness pi` and no `--model`, as before. An empty or `/` model is dropped.
- A report whose `judged-head` is the pull request's head is found under any review name.
- `YMIR_REWORK_ITEMS` is enough to seat a rework.

### Verified

`bash bin/forge/tests/test_rework_spawn.sh`: 66 passed. `bash bin/forge/tests/test_judge_merge.sh`: 118 passed.

### Files

- `bin/forge/rework-spawn.sh`
- `bin/fleet/agents-config.sh`
- `bin/forge/tests/test_rework_spawn.sh`
