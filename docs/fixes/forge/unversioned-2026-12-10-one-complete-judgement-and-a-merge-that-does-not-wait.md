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
  schedules its own retry. A transient user timer named after the review, the head and the attempt runs
  `act <review-id>` again in `YMIR_SEAL_RETRY_EVERY` (default `3min`), at most `YMIR_SEAL_RETRY_MAX` times per head
  (default `30`). The attempt is part of the name because systemd refuses a unit name it has already loaded, so a
  fixed name let exactly one retry run and the second hop died in silence; a retry already waiting is not scheduled
  twice (`YMIR_SEAL_TIMER_LIST_DOOR` names the lister in tests), and a refusal is printed. `YMIR_SEAL_RETRY=off`
  turns it off, and `YMIR_SEAL_RETRY_DOOR` names a stand-in for tests.
- `bin/forge/rework-spawn.sh`:
  - It seats no second worker while any rework errand for the same PR is still live (a status that is not terminal,
    written within `YMIR_REWORK_LIVE_SECONDS`, default 7200), whichever road seated it. The new head's items go into
    that errand's **inbox** (once per head, through `bin/agents/eindri-dispatch.sh steer`, `YMIR_STEER_DOOR` in tests)
    and the door answers `held` (exit 3) — not 0, which let `judge-merge` settle a verdict no worker had received.
  - `judge-merge` leaves a NEEDS-REWORK **unsettled** when the fix step answers `held`, so the next pass tries again.
  - The worker's brief says: do not wait for CI.

### Proof

- `bash bin/forge/tests/test_judge_merge.sh`: 93 passed. The retry cases now include the second hop (a retry that
  fired schedules under its own name, which a stand-in refusing a loaded name proves), a refusal that is said, the
  waiting-guard, and a `held` fix step that leaves the verdict unsettled. The original three (scheduled, bounded, off)
  still hold.
- `bash bin/forge/tests/test_rework_spawn.sh`: 56 passed. The live-errand cases now assert `held` (exit 3), the items
  in that errand's inbox once per head, and the fallback that writes the inbox file when the seat has no steer door;
  a finished or stale errand does not hold the PR, and the brief says not to wait for CI.
- `tests/test_review_spawn_data_home.sh` and `tests/test_claude_seat_roles.sh` still pass.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Can we make it equally
  good but faster?" then "Implement this".
- 2026-12-10 — forseti, errand rework-1037-b998392, at the judge's two items on PR 1037. (1) The seal retry died after
  one hop because the unit name was the review id alone and systemd refused the second as already loaded, silently.
  (2) A live rework errand made `rework-spawn` exit 0, so `judge-merge` settled the NEEDS-REWORK and the new head's
  items reached no worker. Source: the judge's verdict on PR 1037, head b998392bd208.
