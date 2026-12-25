## agents · unversioned · 2026-12-25 — a run that seats no judge leaves the last verdict in place

### Why
The judge's review of PR #1309, item 2. `eindri-review-spawn.sh` set the earlier report aside before the judge-claim checks, the work profile's model refusal and the spawn. Each of those can end the run with no judge seated. By then the last verdict had already moved from `<review-id>.md` to `<review-id>.prior-<stamp>.md`, out of the globs that `review-verdict.sh` and `rework-spawn.sh` read. So the PR lost its readable verdict.

The set-aside is now made only after every precondition has passed: after the claim, after the model and after the dry-run exit, right before the judged record and the spawn. When the spawn fails, `restore_prior_report` puts the earlier report back at `REPORT_PATH`. The test runs the spine itself, from its claim block to its end, with stubbed doors. It proves that a claim refusal, a model refusal, a failed spawn and a dry run each leave the report in place. It also proves that only a seated judge finds the path free.

### Files
- `bin/agents/eindri-review-spawn.sh`
- `bin/agents/tests/test_review_report_set_aside.sh`
