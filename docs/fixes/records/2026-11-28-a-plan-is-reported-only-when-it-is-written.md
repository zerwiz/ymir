## records · unversioned · 2026-11-28 — a plan is reported only when it is written, and never under a taken number

### Why
`bin/records/plan.sh` held two copies of `set_ledger_for_scope`. The second one replaced the first and never resolved a
project's shelf, so the ledger path was empty. `new` then checked freshness against whatever tree it was started from,
answered a number from the board alone (a number already taken), failed to write at the filesystem root, and still
printed `created`. `next` and `list` for a project were wrong the same way. Its test was red.

### What changed
- One copy of the two shelf functions.
- No ledger directory: `next` and `new` refuse.
- The next number is also after the highest number origin's copy of the shelf holds, so an overridden stale ledger
  never takes a number it can see is taken.
- The plan file is created with noclobber; the file and its index row are read back before `created` is said.

### Files
- `bin/records/plan.sh`
- `tests/test_plan_finds_the_shelf.sh`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
