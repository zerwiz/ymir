## forge · unversioned · 2026-12-11 — a skipped judge is not a seated one, the sweep reads open pull requests, reworks have a ceiling

Measured on the heart on 2026-12-11, pull requests waited behind the loop itself:

- The review spine exits 0 when it declines a head (another machine held a stale judge claim). The keeper counted that
  as its one judge and stopped there. One head was reported "the judge is seated" every three minutes for about an
  hour, and the heads after it waited.
- A sweep pass took a median of 165 s over 362 passes. Verdicts held for a seal are never settled, so every pass
  re-read pull requests merged days earlier, several GitHub calls each.
- A head handed to another seat that never answered was handed again twice and then never judged, while the judge here
  stood idle.
- Nothing capped local rework workers; six ran at once at load 17.7 (2026-12-10).

### What changed

No gate changed: every head still needs its own judge's verdict, and the merge door re-checks everything as before.

- `bin/forge/review-watch.sh`:
  - A head the spine declines is named with the reason and passed over; the free judge goes to the next head. A failed
    spawn does the same, and three failures end the pass.
  - A judge whose report carries its verdict block no longer counts as in flight, with or without a terminal status
    line.
  - When the judge here is free, a head handed away more than `YMIR_REVIEW_TAKEBACK` seconds ago (default 600) with no
    verdict is judged here. The claims ledger still refuses a second judge.
- `bin/forge/judge-merge.sh sweep`: a logged, unsettled verdict whose pull request is not in the repository's open list
  is not read again. Nothing is settled by this, so a reopened pull request is read again. An unreadable or full list
  skips nothing.
- `bin/forge/rework-spawn.sh`: at most `YMIR_REWORK_MAX_LIVE` rework workers (default 2, `0` for no ceiling) run here.
  A further one exits 4 without counting an attempt, and `judge-merge` leaves that verdict unsettled.

### Proof

Run on 2026-12-14 on `main` with this change:

- `bash bin/forge/tests/test_judge_merge.sh`: 113 passed, 0 failed
- `bash bin/forge/tests/test_rework_spawn.sh`: 61 passed, 0 failed
- `bash bin/forge/tests/test_review_projects.sh`: 10 passed, 0 failed
- `bash bin/forge/tests/test_review_seat_keeper.sh`: 27 passed, 3 failed. The three concern the keeper's helm and
  already failed on `main` before this change.

New cases cover the rework ceiling, the open-only sweep and the judge taking a head back. They were not run against
the old code. Two changes have no case of their own: a declined head being passed over, and the three-failure stop.

## CHANGE LOG

- 2026-12-11 — an Eindri, errand plan-407-faster-loop. Source: plan 407 and the heart's review-watch journal of
  2026-12-11.
- 2026-12-14 — a worker, errand land-whynot-branches: the change was saved from an uncommitted tree onto main,
  three cases were added, and the proof section now states what was run. Source: the brief of that errand.
