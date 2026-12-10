## forge · unversioned · 2026-12-11 — a seal retry hops more than once, and a held verdict waits for its worker

The judge of #1037 found two faults in the door that PR built (head `b998392bd208`):

1. `bin/forge/judge-merge.sh` named the seal retry's transient timer after the review id alone. When the retry fired
   and scheduled the next one, systemd refused the name as already loaded, and the refusal went to `/dev/null`, so
   exactly one retry ever ran.
2. When a rework errand was already live on the pull request, `bin/forge/rework-spawn.sh` exited 0 and
   `judge-merge.sh` settled the NEEDS-REWORK verdict, so the new head's items reached no worker.

### What changed

- `judge-merge.sh`: the unit name carries the review, the head and the attempt; a retry already waiting is not
  scheduled twice (`YMIR_SEAL_TIMER_LIST_DOOR` names the lister in tests); a refusal is printed. A fix step that
  answers `held` (exit 3) leaves the verdict unsettled.
- `rework-spawn.sh`: a live errand on the same pull request gets the new head's items in its inbox, once per head
  (`bin/agents/eindri-dispatch.sh steer`, then the inbox file as the fallback; `YMIR_STEER_DOOR` in tests), and the
  door answers `held` (exit 3). An inbox that took nothing is exit 1.

### Proof

- `bash bin/forge/tests/test_judge_merge.sh`: 93 passed, 0 failed (second hop under its own name, a refusal said, the
  waiting-guard, a held fix step leaves the verdict unsettled).
- `bash bin/forge/tests/test_rework_spawn.sh`: 56 passed, 0 failed (held is exit 3, items in the live errand's inbox
  once per head, the inbox-file fallback).

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator: committed the work of errand `rework-1037-b998392`,
  whose worker stopped when the machine restarted. Source: the judge's verdict on PR 1037, head `b998392bd208`.
