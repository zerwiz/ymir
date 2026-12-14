## forge · unversioned · 2026-12-14 — PR #1175 catches up with main

### Why
PR #1163 landed on main and collided with #1175 in the one-judge road of `review-watch.sh`, so no CI ran on its head.

### Files
- `bin/forge/review-watch.sh` (the merge of `origin/main` into `eindri/parallel-judges-407`)
- `bin/forge/tests/test_judge_place.sh`

### What
The one-judge road keeps main's breaker accounting (`no-op`, `success`, `blocked`), take-back and failed-spawn count.
A skipped spine is detected one way, by `spine_skip` reading the spine's file, never its pipe. The spine call closes
the keeper's lock (`8>&-`), so a seat it raises cannot hold it. The placement road now clears the hand-off mark of a
head it took back and seated.

### Verified
`test_judge_merge.sh` 152/0, `test_judge_place.sh` 31/0, `test_review_projects.sh` 10/0. The new placement test
fails without the line that clears the mark.
