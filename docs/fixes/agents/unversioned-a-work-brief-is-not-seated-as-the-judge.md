## agents · unversioned · 2026-12-14 — a brief that asks for work is not seated as the judge

### Why

`eindri-role.sh choose` counted craft words. "Finish it and open the PR for review" scored highest for Forseti, whose
seat is read-only, so the worker could not commit.

### Now

A brief that asks to finish, commit, rework or open a pull request is not guessed onto Forseti, unless it opens by
asking for a judgement (review, judge, verify, audit). An explicit `--role` is unchanged.

### Verified

`bash bin/agents/tests/test_eindri_role.sh`: 6 passed (3 failed before). Gate row `eindri-role-guess`.

### Files

- `bin/agents/eindri-role.sh`
- `bin/agents/tests/test_eindri_role.sh`
- `bin/gates/checks.d/9331-eindri-role-guess.sh`
