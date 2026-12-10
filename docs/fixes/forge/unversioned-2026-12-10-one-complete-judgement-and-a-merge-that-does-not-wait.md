## forge · unversioned · 2026-12-10 — one complete judgement, judged beside CI, merged when green, one worker per PR

Measured on the heart on 2026-12-10, a pull request took hours from first push to merge, and most of it was waiting:

- #1021, #1028, #1029 and #1035 each went three or four judgement rounds, and later rounds raised faults that already
  stood at the first judged head.
- Workers polled CI before they finished, so the judge was seated only after a 20–45 minute gate.
- An approval that met a pending gate was left for "the next pass", and that pass, review-watch, was not running.
- Two rework workers fixed the same items on one branch, twice (#1021, #1025).

### What changed

- `.agents/assets/templates/review-brief.template.md`:
  - **ONE COMPLETE PASS.** The first judgement sends the whole list. A re-judgement raises only earlier items still
    unanswered, faults the new commits brought in, and, always, a red gate, private data or a security or data-loss
    fault. Older misses go under `## Notes`. The earlier verdicts on the PR are now an input.
  - **CI DOES NOT GATE YOUR JUDGEMENT.** A pending check is the door's to wait for, so `seal-ready` no longer waits for
    green. A red check is still an item.
- `bin/forge/judge-merge.sh`: an APPROVE that meets a pending gate, or a mergeability GitHub has not computed yet,
  schedules its own retry. A transient user timer named after the review runs `act <review-id>` again in
  `YMIR_SEAL_RETRY_EVERY` (default `3min`), at most `YMIR_SEAL_RETRY_MAX` times per head (default `30`).
  `YMIR_SEAL_RETRY=off` turns it off, and `YMIR_SEAL_RETRY_DOOR` names a stand-in for tests.
- `bin/forge/rework-spawn.sh`:
  - It seats no second worker while any rework errand for the same PR is still live (a status that is not terminal,
    written within `YMIR_REWORK_LIVE_SECONDS`, default 7200), whichever road seated it.
  - The worker's brief says: do not wait for CI.

### Proof

- `bash bin/forge/tests/test_judge_merge.sh`: 85 passed, including the three new retry cases (scheduled, bounded, off).
- `bash bin/forge/tests/test_rework_spawn.sh`: 44 passed. The new cases (a live errand from another road holds the PR,
  a finished or stale one does not, the brief says not to wait for CI) fail on main's script.
- `tests/test_review_spawn_data_home.sh` and `tests/test_claude_seat_roles.sh` still pass.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Can we make it equally
  good but faster?" then "Implement this".
