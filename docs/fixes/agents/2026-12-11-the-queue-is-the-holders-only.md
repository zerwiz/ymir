## agents · 2026-12-11 — the wake queue is the arm holder's wire, and only its own pane may use it

The judge of PR #1038 (head `e95d98622b27`) found four faults in the full-box fallback that
`bin/agents/eindri-send.sh` gained on 2026-12-10 (`docs/fixes/agents/2026-12-10-a-full-box-queues-the-line.md`).

### What was wrong

1. **The fallback fired for every pane.** When any target's input box held text, the door queued the line
   into the arm holder's wake queue and returned 0. A worker's, a stall's or an answer's line therefore
   waited in the *holder's* queue, and `bin/agents/eindri-answer.sh` read that 0 as "spoken in the worker's
   pane" and marked the question answered — a question the worker never heard.
2. **A pane on another machine was queued into this machine's arm**, and its row said `this machine`, so a
   far pane's line reached the wrong arm.
3. **The queued row broke the documented report**: `target` carried the resolved pane instead of what the
   caller named, and `sent=yes` was unexplained while the header still described the old exits.
4. **The test had no case for the branch.** `bin/agents/tests/test_eindri_send.sh` passed case 2 only
   because this machine had no arm to queue to; with a stub arm it was 33 passed, 2 failed.

### What changed

- `bin/agents/eindri-send.sh`: the queue is taken **only** when the full box is the arm holder's own pane.
  The holder is asked of `bin/fleet/arm-holder-pane.sh` (the one owner of that answer, the same door
  `bin/agents/reply.py` asks), falling back to the arm's own note `$STATE/.arm.pane`; an answer that cannot
  be resolved means *not the holder*, never a guess. A target on another machine is never queued here —
  that queue belongs to that machine's arm — and the refusal names the machine.
- The queued row is the documented TOON with the truth in it: `target` is what the caller named, `machine`
  is named, `road=wake-queue`, `sent=yes`, `state=queued`. The header now documents `road`, `state`, both
  example rows and every exit, and `--help` prints the whole header.
- The arm door and the holder-pane door are stubbable (`EINDRI_SEND_ARM`, `EINDRI_SEND_HOLDER`), so the
  test proves the guard instead of proving that this machine happens to hold no arm.

### Proof

- `bash bin/agents/tests/test_eindri_send.sh` → **52 passed, 0 failed**. Against this branch's previous head
  the same file is 45 passed, 6 failed, so the new cases test the change and not the machine.
- New cases: a worker's full box is refused and the queue is never written · the holder's own full box is
  queued and the row is exact · an errand named as the target keeps its name in the row · a queue that
  refuses leaves the door at exit 3 · a full box on another machine is refused with the machine named.
- Gate: `bin/gates/checks.d/0382-safe-send.sh` → PASS.
- Neighbouring doors still green: `test_reply.sh` 59/0 · `test_errand_doors_find_the_seat.sh` 7/0 ·
  `test_eindri_stall.sh` 28/0 · `test_tell_doors.sh` 28/0.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator: the four faults the judge named on PR 1038
  head `e95d98622b27` are mended and proved. Source: the judge's verdict on PR 1038, items 1–4.
