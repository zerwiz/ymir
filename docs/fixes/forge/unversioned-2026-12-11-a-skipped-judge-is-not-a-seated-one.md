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
  - The breaker gates the seat, whichever road seats it (a fresh head or one taken back): the budget and the head's
    attempt are claimed before the spine is called. A declined run closes its attempt `no-op` and a failed spawn
    closes it `blocked`, so neither is ever read as a judge still sitting; a seated judge closes it `success`.
  - The spine is named as a door (`YMIR_REVIEW_SPINE_DOOR`, default `bin/agents/eindri-review-spawn.sh`), so the
    keeper's own decisions can be tested without seating a live judge.
- `bin/forge/judge-merge.sh sweep`: a logged, unsettled verdict whose pull request is not in the repository's open list
  is not read again. Nothing is settled by this, so a reopened pull request is read again. An unreadable or full list
  skips nothing.
- `bin/forge/rework-spawn.sh`: at most `YMIR_REWORK_MAX_LIVE` rework workers (default 2, `0` for no ceiling) run here.
  A further one exits 4 without counting an attempt, and `judge-merge` leaves that verdict unsettled.

### Proof

Run on 2026-12-14 on `eindri/land-loop`, rebased onto `main` (the breaker of #1155 and this change in one file):

- `bash bin/forge/tests/test_judge_merge.sh`: 138 passed, 0 failed
- `bash bin/forge/tests/test_rework_spawn.sh`: 61 passed, 0 failed
- `bash bin/forge/tests/test_review_projects.sh`: 10 passed, 0 failed
- `bash bin/forge/tests/test_review_seat_keeper.sh`: 27 passed, 3 failed. The three concern the keeper's helm and
  already failed on `main` before this change.

New cases cover the rework ceiling, the open-only sweep, the judge taking a head back (and the taken-back head
reaching the breaker like any other seat), a declined head being passed over (named with the spine's reason, the next
head seated in the same pass, no hand-off mark, the attempt closed `no-op`), the three-failure stop (two failures pass
on, the third ends the pass, each attempt closed `blocked`), and the in-flight count freed by a report carrying the
verdict block newer than the seat — and not by an older report or one without the block.

The control run, the same cases against the old code: `origin/main`'s `bin/forge/review-watch.sh` with only the test
seam above added, and the new tests otherwise unchanged — 125 passed, 13 failed. The thirteen are the take-back case
and this round's: a declined head named, the next head seated in the same pass, the spine asked for the second head,
the breaker's terminal reasons, the taken-back head seated, its mark cleared, the take-back reaching the breaker, the
three-failure stop, each failure said, the failed spawn closed `blocked`, and the verdict block freeing the seat. The
three cases that assert the in-flight count is NOT freed (an older report, a report with no block) pass on the old
code too, as they must.

## CHANGE LOG

- 2026-12-11 — an Eindri, errand plan-407-faster-loop. Source: plan 407 and the heart's review-watch journal of
  2026-12-11.
- 2026-12-14 — a worker, errand land-whynot-branches: the change was saved from an uncommitted tree onto main,
  three cases were added, and the proof section now states what was run. Source: the brief of that errand.
- 2026-12-14 — forseti, errand rework-1163-6c69402 (rework of pull request #1163): rebased onto main, so the breaker
  of #1155 and this change stand in one file, and the seat is gated by the breaker on every road — a declined run
  closes `no-op`, a failed spawn `blocked`, a seated judge `success`; the spine became a named door for the test.
  Cases added for the declined head, the three-failure stop, the taken-back head seated here, and the in-flight
  count; the control run against the old code is recorded, and "two changes have no case of their own" is gone. The
  registers were re-woven in the same commit, since this change moves the line counts the forge register carries.
  Source: the judge's three items on #1163.
