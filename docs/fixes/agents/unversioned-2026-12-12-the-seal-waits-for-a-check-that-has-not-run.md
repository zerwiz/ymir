## agents · unversioned · 2026-12-12 — the seal waits for a check that has not run

### Why

The judge's two items on the second head of #1113 were both true.

1. **A queued row was hidden.** The key became `startedAt` because a running row's `completedAt` is
   `0001-01-01`, but a **queued** row has not started either: its `startedAt` is `0001-01-01` too. A
   stamp-ordered key therefore put an unrun check *below* an older green one, and the door would
   merge past a check that had not run. The same class as the fault this branch exists to fix, one
   layer in.
2. **The record claimed work the head does not carry.** The notes and the pull-request body still
   named `ship.sh`/`ship-watch.sh` as if the branch touched them, counted the selftest's rows wrongly,
   named `bin/agents/INDEX.md` in a file list although the branch carries no hunk there, and one note
   said `bin/agents` was untouched although `pr-seal.sh` lives in it. A record that overstates a change
   is a fault in the record, not a detail.

### What changed

- `bin/forge/check-rollup.py`: `_unfinished()` — a CheckRun whose `status` is not `COMPLETED`, or a
  StatusContext whose `state` is `PENDING`/`EXPECTED`/empty, ranks above every finished row; then
  `startedAt`, then `completedAt`. The door waits for an unanswered check rather than merging past it.
- `bin/forge/check-rollup.py --selftest`: a queued row with both stamps `0001-01-01` is planted, in
  both orders (`check-rollup --selftest: 9 ok`).
- `bin/forge/tests/test_check_rollup.sh`: the same case through the CLI, as check 5 of seven.
- Both earlier notes corrected to what the head carries: no reader but the seal's two roads, the test's
  real count, `bin/agents/INDEX.md` named only where it is factually true (it carries no hunk because
  `pr-seal.sh` is an existing door the index already lists). The pull-request body is corrected in the
  SAME round this note arrives in — it cannot be corrected by a note that precedes it, and this note
  said it was, which is the same fault it is about.

### Test

`bash bin/forge/tests/test_check_rollup.sh` — `check-rollup.test: all ok` (seven checks).

### Files

- `bin/forge/check-rollup.py`
- `bin/forge/tests/test_check_rollup.sh`
- `docs/fixes/agents/unversioned-2026-12-12-the-seal-judges-the-newest-check-row.md`
- `docs/fixes/agents/unversioned-2026-12-12-the-newest-check-row-is-the-latest-started.md`
