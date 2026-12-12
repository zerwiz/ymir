## gates · unversioned · 2026-12-12 — the rework of #1052 reaches main

### Why
The judge's rework of #1052 (`aab70eabc`) was pushed to `eindri/checks-that-lie` 29 minutes after #1052 merged. No pull request carried it, so `main` kept the old wards and the old `--pr auto`, while #1052's two fix notes already described the rework. Found by plan 410 Part B, the sort of every unmerged remote branch.

### Files
- the nine delegating wards under `bin/gates/checks/` and their helpers (`registers.sh`, `inventory.sh`, `capabilities.sh` and the rest)
- `bin/agents/eindri-acclaim.sh`
- `.agents/tests/defaults-guard-seat-paths.test.sh`, `bin/gates/tests/test_guards_judge_their_repo.py`, `bin/agents/tests/test_acclaim_pr_close.py`

### What
The commit is cherry-picked unchanged. A delegating ward runs its helper from its own code and passes the judged repository as `--root`; `--pr auto` keeps a PR url already in the line; the seat-paths test passes `--repo`.

### Verified
`test_guards_judge_their_repo.py` 55 wards, 0 failures; `test_acclaim_pr_close.py` 18 passed. `defaults-guard-seat-paths.test.sh` keeps one failure that `main` also has ("the mended tree FAILS the ward"); `main` has two more, which this clears.

## CHANGE LOG

- **2026-12-12** — opened (errand land-or-retire, plan 410 Part B).
