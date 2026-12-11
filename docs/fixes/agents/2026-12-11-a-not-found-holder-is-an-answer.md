## agents · 2026-12-11 — a not-found holder is an answer, and the send test is fenced from the live arm

The judge of #1038 (third round, head `220f6134a`) found three items:

1. `bin/agents/tests/test_eindri_send.sh` let the door read the live seat's `.arm.pane` (and write to the live state
   through `BROKK_STATE_OVERRIDE`), so on a seat whose helm stands in `w1:p1` it went 49/3.
2. `holder_pane()` in `bin/agents/eindri-send.sh` read the arm's note whenever `bin/fleet/arm-holder-pane.sh`
   answered `not-found`, so a stale note could still send a worker's line to the holder's queue.
3. The catalogue entry `02-114` had no CHANGE LOG line for the full-box exception.

### What changed

- `eindri-send.sh`: a `not-found` from the holder door is final; the note is read only when the door is missing or
  says nothing.
- The test exports its own `YMIR_STATE_DIR`, unsets `BROKK_STATE_OVERRIDE` and `BROKK_HELM_STATE`, and adds case 2d2:
  the door says not-found, the note names the target, the box is full → exit 3 and an empty `arm.log`.
- The catalogue entry carries its 2026-12-11 line and the count 54.

### Proof

- `bash bin/agents/tests/test_eindri_send.sh`: 54 ok, 0 failed; and 54/0 again with `YMIR_STATE_DIR` set to a dir whose
  `.arm.pane` is `w1:p1`.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator. Source: the judge's verdict on PR 1038, head
  `220f6134a`.
