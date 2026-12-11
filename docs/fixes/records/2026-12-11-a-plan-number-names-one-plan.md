# records · 2026-12-11 — a plan number names one plan

## Files
- `bin/records/plan.sh`: `number_holders()` reads every plan file carrying a number, on the shelf and in origin's copy
  of it; `new` refuses a held number and names the holder; `new --number N` asks for one number; a caller that finds a
  second holder after writing removes its own file and refuses
- `tests/test_plan_finds_the_shelf.sh` (+4 cases)
- `docs/features/the-plan-ledger-and-runes.md`: how to open a plan

## Why
In one project's ledger 29 numbers each named two files, so a bare plan number no longer said which plan was meant.
The door took "highest plus one" and checked only that the same file name was free: two callers with different slugs
could both be given one number, and an asked-for number was silently ignored.

## Proof
`bash tests/test_plan_finds_the_shelf.sh` — all cases pass, six runs, including six callers at once.

Plans written by hand, without the door, are not covered by this.
