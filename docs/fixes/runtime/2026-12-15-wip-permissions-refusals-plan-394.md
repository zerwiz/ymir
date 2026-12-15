# Work in progress: outbound and spawn refusals from the permissions file (plan 394)

**Not for merge.** The branch is pushed so the work does not live on one disk only.

## What it holds

- `bin/records/permissions.py` answers whether an outbound send or a worker spawn is refused.
- `bin/agents/eindri-start.sh`, `bin/agents/einherjar-spawn.sh` and the letters sender ask it first.

## What is missing

- No test was written or run for the new refusals.
- One assertion in `bin/records/tests/test_permissions.sh` no longer matches.
