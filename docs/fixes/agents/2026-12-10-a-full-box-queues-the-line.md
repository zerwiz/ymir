## agents · 2026-12-10 — a full input box queues the line, and a dead lease reads as vacant

Measured on 2026-12-10:

- `bin/agents/eindri-send.sh` refused a judge's verdict because the helm's input box held someone's unsent words. The
  line never arrived, and the verdict waited in a pane for a person to press Enter.
- The arm's lease named a dead pid for a day. `bin/time/saga-session-start.sh` still said "held by", every door
  answered "held", and 359 wakes piled up behind it.

### What changed

- `bin/agents/eindri-send.sh`: a full box is still never cleared, but a line meant for the ARM HOLDER's own pane goes
  by its wake queue (`bin/voice/rodd-arm.sh tell`), the road `bin/agents/answer.sh` already uses. The queued line names
  the pane it was meant for. A worker's box, and any pane on another machine, stays a refusal (exit 3) — see the
  correction below for why that limit is the fix, not a detail.
- `bin/time/saga-session-start.sh`: the arm line checks the lease's pid first. A dead pid reads as "the arm is vacant;
  `bin/voice/rodd-arm.sh hold` takes it".

### Proof

- `bash bin/time/tests/test_dead_arm_lease.sh`: 3 passed, 0 failed; against main's head it fails 2 of 3. The test now
  loads `head_arm` with a stub `rodd-arm.sh who`, because the whole head waits on the seat's bootstrap and timed out.
- The batch was rebuilt so its diff against `origin/main` holds only this change: the older errand bodies that had
  reverted `judge-merge.sh`, `rework-spawn.sh`, `eindri-review-spawn.sh`, `snotra-bot.sh` and two fix notes are
  restored to main's text (judge of #1038, items 1–5).

## Correction (2026-12-11) — the queue is the holder's wire, and only the holder's pane may use it

The first cut fired for EVERY full box, so a worker's, a stall's or an answer's line waited in the holder's
queue while the caller read the door's 0 as "spoken in the worker's pane" (which is how
`bin/agents/eindri-answer.sh` marked a question answered that the worker never heard), a far pane's line
reached this machine's arm, and the queued row broke the documented report. The door now takes the queue only
for the arm holder's own pane and never for another machine, and the row is the documented TOON. The whole
account and its proof: `docs/fixes/agents/2026-12-11-the-queue-is-the-holders-only.md`.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator: the fix note the judge of #1038 asked for (item 6), and
  the pane named in the queued line. Source: the judge's verdict on PR 1038, head `270ac9b109f6`.
- 2026-12-11 — forseti (the heart's PR loop), for the operator: the queue fallback is limited to the arm holder's own
  pane, a far machine is never queued here, the queued row is the documented TOON, and the test stubs the arm and
  proves each case. Source: the judge's verdict on PR 1038, head `e95d98622b27`, items 1–4.
