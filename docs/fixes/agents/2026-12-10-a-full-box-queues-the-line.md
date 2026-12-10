## agents · 2026-12-10 — a full input box queues the line, and a dead lease reads as vacant

Measured on 2026-12-10:

- `bin/agents/eindri-send.sh` refused a judge's verdict because the helm's input box held someone's unsent words. The
  line never arrived, and the verdict waited in a pane for a person to press Enter.
- The arm's lease named a dead pid for a day. `bin/time/saga-session-start.sh` still said "held by", every door
  answered "held", and 359 wakes piled up behind it.

### What changed

- `bin/agents/eindri-send.sh`: a full box is still never cleared, but the line now goes by the holder's wake queue
  (`bin/voice/rodd-arm.sh tell`), the road `bin/agents/answer.sh` already uses. The queued line names the pane it was
  meant for, because the queue reaches the arm's holder, not necessarily that pane. Exit 3 stays only when the queue
  refuses it too.
- `bin/time/saga-session-start.sh`: the arm line checks the lease's pid first. A dead pid reads as "the arm is vacant;
  `bin/voice/rodd-arm.sh hold` takes it".

### Proof

- `bash bin/time/tests/test_dead_arm_lease.sh`: 3 passed, 0 failed; against main's head it fails 2 of 3. The test now
  loads `head_arm` with a stub `rodd-arm.sh who`, because the whole head waits on the seat's bootstrap and timed out.
- The batch was rebuilt so its diff against `origin/main` holds only this change: the older errand bodies that had
  reverted `judge-merge.sh`, `rework-spawn.sh`, `eindri-review-spawn.sh`, `snotra-bot.sh` and two fix notes are
  restored to main's text (judge of #1038, items 1–5).

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator: the fix note the judge of #1038 asked for (item 6), and
  the pane named in the queued line. Source: the judge's verdict on PR 1038, head `270ac9b109f6`.
