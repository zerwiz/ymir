## gate · unversioned · 2026-12-15 — batched delivery: one script, one batch per repository, trial on every machine

### Why
The operator asked for pull requests and merges in two batches a day, made by a script and not an agent (home plan 391, *Batched delivery, twice a day*). `gather.sh` merged one repository's finished branches and opened its PR, but built nothing and installed nothing.

### Files
- `bin/forge/batch-delivery.sh` · `bin/forge/batch_delivery.py` (new)
- `bin/forge/gather.sh` · `bin/forge/pr-open.sh`
- `.agents/tests/gather.test.sh`
- `config/batch-delivery.json.example` (new) · `config/cron.yaml.example`
- `.agents/tests/batch-delivery.test.sh` (new)
- `docs/features/batched-delivery.md` (new)

### What
`batch-delivery.sh run` gathers each configured repository, builds once, installs every app side by side on every named machine, checks and removes it, and opens one PR per repository only when every trial passed. `urgent` does the same for errands marked priority 1 and never opens a PR. An agent is told only of a conflict or a failed check, once for each. It does not merge: the merge door does, after the reviewer's APPROVE. It enables no timer.

`gather.sh` gained `GATHER_EXPECT_HEAD` (ship the proven head or none, exit 5), does not re-run a gate on a head the same batch already passed, and uses the house's worktree and PR doors for a repository that has none (`pr-open.sh` then takes `PR_OPEN_DIR`, the gathered checkout, so the PR opens in that repository).

The urgent lane carries every installed fix until its commits are in the base, asks each machine's desk before `activate`, and removes the packed bundle and its own finished batches. Logs and rows are redacted before they are cut.

### Verified
`.agents/tests/batch-delivery.test.sh` and `.agents/tests/gather.test.sh` pass. The machines, the apps, the PR step and the agent are stand-ins in the test. No real machine, app build or PR was exercised.

## CHANGE LOG

- **2026-12-15** — opened.
- **2026-12-15** — errand rework-1289: body brought up to date with the mends for the judge's six items on pull request 1289.
