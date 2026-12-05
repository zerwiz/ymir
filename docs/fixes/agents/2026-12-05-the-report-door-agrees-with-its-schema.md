# The report door agrees with its schema, and the night report reads it

**Date:** 2026-12-05 · **Component:** agents · **Found by:** the judge, on PR #1001 at `e023a7ba4`

## What broke

- `bin/agents/report_struct.py` `problems()` passed a report that `config/report.schema.json` refuses: an unknown
  field, `true` for a count (a Python bool is an int), and extra keys inside `tests` or `evidence`.
- Nothing read the new block: `bin/day/night_seat.py` still took the first `where:` line of the report.
- `test_report_struct.sh` printed "all passed" when the shipped schema was missing or not JSON (no failure branch).
- The card sat above the docstring, so `bin/agents/INDEX.md` described the file as `card:`.
- Skírnir's card allowed `systems/skirnir/services/*`, which includes `keeper-init.sh`, the switch for plan 101's
  reversal that plan 390 leaves to the operator. The Skírnir fix note also gave 8 tests where 9 run.

## The fix

`problems()` checks the closed shape (the six fields, no others; integers that are not booleans; `tests` and each
`evidence` item exactly their keys). `night_seat.py` reads `where` and `pr` from the block and falls back to the
`where:` line only for an old report. The schema test has its failure branch. The docstring is above the card, and the
INDEX is regenerated. `keeper-init.sh` stays at ask by a later, more specific rule on the card. The count is 9.

## The test

`bin/agents/tests/test_report_struct.sh` 22/0 (six refusals, one pass, and the schema and the door compared field for
field); `bin/day/tests/test_night_report.py` 10/0; `systems/skirnir/tests/test_keeper.py` 9/0.

## CHANGE LOG

- 2026-12-05 — written with the fix.
