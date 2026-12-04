# Forge: the judge sees the result, raw output beats the verdict, and a PR body is read back

**Plan 387, phases 2 to 4. Built 2026-12-03.**

## Why

Reviews read the worker's own report, so a judge could grade the story instead of the code. An approval could stand
over a run whose own output showed a failure. A PR body was sent and never checked.

## What changed

| Phase | File | Change |
|---|---|---|
| 2 | `.agents/assets/templates/review-brief.template.md` | The judge's inputs are named: the request, the three-dot diff, its own checks, and the rules on `main`. The worker's report, status, notes and plan are off limits. |
| 2 | `bin/forge/judge-merge.sh` | `verdict_void`: an APPROVE is void when the judge's report cites the worker's report or status, or when the PR carries worker notes (`REPORT.md`, `PLAN.md`, `NOTES.md`, `brief.md`, `.eindri/`). Nothing merges, and the PR gets one comment saying why. |
| 3 | `bin/forge/judge-merge.sh` | An APPROVE whose own report shows a failed run (a `FAIL` line, a failure count above zero, a red result) is void. The judge can add a reason to block and never remove one. |
| 4 | `bin/forge/pr-open.sh` | After `gh pr create` the body is fetched and compared. A mismatch or an empty body exits 4, and the URL is still printed. |
| 4 | `bin/forge/gather.sh` | Exit 4 from the opener is a warning, not "the PR could not be opened". |

## Tests

- `bin/forge/tests/test_judge_merge.sh`: three new cases. An approval that cites the worker's report is void, a PR
  carrying `REPORT.md` is void, and an approval over a `FAIL` line is void. None of them merges.
- `bin/forge/tests/test_pr_read_back.sh` (new): a matching body passes, while a differing or empty body exits 4.
