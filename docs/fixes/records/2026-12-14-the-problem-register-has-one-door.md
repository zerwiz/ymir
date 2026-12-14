## records · unversioned · 2026-12-14 — the problem register has one door (plan 424)

### Why

The problem register (`$YMIR_HOME/hodd/reports/problems/<project>.md`) was opened on 2026-12-13 and had no writer.
Seats edited it by hand. Within one day the register showed three faults, and the new door's own `check` names them:

- the header said `row[37]` while the block held 36 rows
- one id (P-0026) was carried by two rows
- a row (P-0036) was appended after the CHANGE LOG, outside the block

A register that anyone edits by hand is not a record a machine can act on.

### What changed

`bin/records/problem.sh` (with `bin/records/problem_register.py`) is the one door:

- `add <project> --what … --evidence … --owner …` files a row. It refuses a row with no evidence (`none`, `-` and `?`
  count as none), no owner or no `what`. It refuses an id already used anywhere in the file. It assigns the next free
  `P-<nnnn>` when none is given. It inserts the row after the last row of the block, touches no existing row and keeps
  N in the header true.
- `move <project> <id> --by <seat> [--state|--owner|--plan|--guard|--evidence]` changes only that row, in place. It
  records the change in the CHANGE LOG. It refuses `state=guard` while guard is `none`, and it refuses an id carried
  by two rows, because the move would be a guess.
- `check <project>` is read-only. It reports a wrong N, duplicate ids, rows outside the block, and rows missing
  evidence or an owner.
- Every write runs inside the home door: `home-sync.sh begin` first, then `ship "<msg>" hodd/reports/problems/<project>.md`.
  The door is never bypassed. `PROBLEM_HOME_SYNC` points it at a stub in tests only.

### The guard

`bin/gates/checks/problem-register-check.sh` runs the door against a throwaway home with a stub home door. It goes red
when any of these happen:

- (d) a row with no evidence is filed
- a row with no owner, or a reused id, is filed
- `state=guard` is accepted while guard is `none`
- an add rewrites or reorders an existing row, or N is wrong
- a write skips `begin` and `ship`

Against main, where there is no door (`PROBLEM_DOOR=<a missing path>`), the check prints 12 cases and 11 fail. Against
this door, all 12 pass.

Source: plan 424 (the home's ymir ledger).
