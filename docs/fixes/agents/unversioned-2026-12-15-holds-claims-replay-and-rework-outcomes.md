## agents · unversioned · 2026-12-15 — a rework ends with a commit or rework-empty, and a wedged seat is re-seated

Plan 439: half of rework errands ended with no commit and said nothing, and a live review seat that refused every
prompt left pull requests unjudged.

### What changed

- `bin/agents/eindri-acclaim.sh` checks a `rework-*` errand's worktree against the judged head when it ends `done`
  (or unproven): with no new commit it writes `state/rework-empty/pr-<n>-<errand>.md` with the reason, re-opens the
  PR item (`state/.rework/pr-<n>.reopen`), wakes the arm and comments on the pull request once (P-0132).
- `bin/forge/review-seat.sh ask` re-seats a wedged idle judge once (closes its own pane, raises a fresh agent through
  `ensure`, asks once more) instead of dying on "the judge did not take the prompt" (P-0071).
- `bin/agents/eindri-revive.sh` accepts the judge's own profile (`acceptEdits` + `claude-judge.settings.json`) as
  permitted, so a working judge is no longer called ALIVE BUT REFUSED EVERY TOOL (P-0162).

Test: `bin/forge/tests/test_rework_commits.sh` and `bin/forge/tests/test_review_seat_keeper.sh`, both in gate
`verdict-record`.
