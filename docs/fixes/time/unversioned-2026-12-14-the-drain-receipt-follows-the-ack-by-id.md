## time · unversioned · 2026-12-14 — the drain receipt follows the ack by id

### Why
The judge's item on #1188 (`d9800fe66`): the PR conflicted with main after #1163 and #1183 merged. Main's #1183
(plan 425) rewrote the ack in `bin/time/saga-wake-drain.sh`: a wake is acknowledged by id, or by `--all-read` only
when the last drain printed it whole, and a collapsed report row stays queued. #1188 had added the veil receipt to
the old ack.

### Files
- `bin/time/saga-wake-drain.sh` (the collapsed report row, `drain_receipt`, the `ack` branch)
- `.agents/tests/saga-wake-drain-classes.test.sh`

### What
Main's ack is kept whole. `drain_receipt` takes the files of acknowledged lines (by default everything the last
drain printed whole) and runs in both paths: after an ack by id on exactly the acked lines, and after `--all-read` or
a bare ack. The collapsed report row keeps main's wording with #1188's RECEIVED note. The test drains `--full` before
the ack that receipts; a new case proves a collapsed row left queued by a bare ack is not receipted, and another that
an ack by id receipts that wake's veil id and not the others.

### Verified
`saga-wake-drain-classes` 37 passed, 0 failed (36/1 with the by-id receipt line removed) · `test_veil` 33/0 ·
`test_veil_reaches_the_arm` 27/0 · `test_landing_owed` 47 ok · `test_saga_land_warnings` 18/0.
