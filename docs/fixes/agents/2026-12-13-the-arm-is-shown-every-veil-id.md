# The arm is shown every Veil id, and a closed PR settles only when no work still owes a landing

**Date:** 2026-12-13 · **Component:** agents (`bin/agents/veil.py`, `bin/agents/veil.sh`,
`bin/agents/eindri-acclaim.sh`, `bin/time/saga-wake-drain.sh`, `bin/ward/trouble.py`) · **Plan:** 350 B

## What was wrong

On the heart the arm holder is a pi session. Over two days it answered `veil.sh received` for **2 of 280**
reports. The trouble panel's `receipts` row stayed red, and a person cleared 272 by hand. The model was not
the fault: both times an id reached it, it answered within 12 seconds. The id almost never reached it.
The ledger and the wake ledger show three breaks:

1. **The id rode no wake.** `eindri-acclaim.sh` recorded the id with `veil.sh send --queued`, which means
   "the wake I am about to write carries it". When the handoff failsafe had delivered the errand first (on
   PR #1119 it was 5 seconds earlier), the acclaim wrote no wake. So the id was in the ledger and in no line
   the arm reads. Only 1 of the 179 errand wakes in the heart's wake ledger carried a Veil id.
2. **The sweep's resend went to a pane that does not exist.** `veil.sh sweep` resent only through
   `eindri-notify.sh`, which looks for the lock owner's herdr pane. A pi arm has none (`.arm.pane` named a
   pane from November 18). All 45 resends ended "no live pane for the lock owner". After three tries the sweep
   stopped trying.
3. **A collapsed row hid the ids.** When two or more errand reports wait, `saga-wake-drain.sh` folds them
   into one `REPORTS` row that names the errands and drops each line's `[veil <id> — answer: …]` part.

## What changed

- **The acclaim:** when another road already delivered the errand, the id goes out on the arm's own road
  (`veil.sh send` without `--queued`, which uses `rodd-arm.sh tell`). `--queued` is used only when the
  acclaim really writes the wake.
- **The sweep:** a resend the pane did not take goes into the arm's own queue (`rodd-arm.sh tell`, class
  report), once. Every holder drains that queue, and the pi watcher wakes on it. The three-try pane retry
  still stands for when the arm refuses too.
- **The drain:** the collapsed `REPORTS` row now lists every Veil id it folds, with
  `bin/agents/veil.sh received <id>`.
- **SETTLED (new stage):** a report about a pull request that is already MERGED needs no
  receipt. The sweep writes a `settled` event naming the PR and its state, and the stage reads
  `SETTLED`. It is never a fake `RECEIVED`, and `received` still works on it afterwards. The PR is
  found only from a PR URL in the text or a review errand's name (`agent pr-<owner>--<repo>-<n>-review`).
  A bare `PR #n` is never guessed. An OPEN or unread PR is live work and stays owed. `VEIL_SETTLE=off`
  turns it off. The trouble panel does not count a settled item.
- **A CLOSED PR is not a landing.** `settled_by()` first treated CLOSED like MERGED, so a report about a
  closed, unmerged pull request was settled, left the pending list, and never reached `cmd_answer`, where
  `owed_row()` writes the landing duty; `bin/forge/landing_owed.py` counts only an OPEN or MERGED PR as
  landed, so that work went silently unowed (measured on the real closed PR #1087). Now a CLOSED PR settles
  only when `owed_row(it, check=True)` finds no landing duty behind the report — a scout or review errand,
  or a branch another OPEN or MERGED PR carries. Otherwise the item stays `UNRECEIVED` and keeps waiting for
  a receipt, which is where the duty is written.
- **The settle cache keeps the answer, not only the when.** `settle-asked.json` holds `{"ts", "st"}` per PR
  URL, so ten reports about one closed PR cost one GitHub question and each is answered from it inside
  `VEIL_SETTLE_EVERY_S` (600); an older cache holding a bare number still throttles.

The Allfather's rule is unchanged: the holder must say RECEIVED for live work.

## Proof

- `bash bin/agents/tests/test_veil_reaches_the_arm.sh`: 20 passed, 0 failed for the arm roads, then 24 passed,
  0 failed with the closed-PR section. The three new checks fail on the judged head `532861350591` (21 passed,
  3 failed): a ship report on the CLOSED PR with an unlanded branch stays `UNRECEIVED` and in `pending`, a
  review (scout) errand on the same CLOSED PR still settles, and no `settled` event is written for the unlanded
  one. Against `origin/main` 11 fail, because main has no SETTLED stage at all.
- `bash bin/agents/tests/test_veil.sh`: 26 passed, 0 failed. The three-try pane case now refuses the arm
  as well, so it still proves the retry.
- `bash bin/ward/tests/test_trouble.sh`: all passed.
