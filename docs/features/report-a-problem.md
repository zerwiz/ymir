# Report a problem

A button on the house's pages (Valaskjálf, the Gimlé desk, Bilskirnir). The operator writes a few words. The house
files them as one row in the problem register and wakes the arm holder.

## The one door

`bin/records/report-problem.sh --page <name> --text <words>`

- It files the row through `bin/records/problem.sh`. The owner is this machine's `primary` seat.
- It wakes the arm holder on this machine, or the fleet's holders when this machine has none.
- It prints `filed P-nnnn` and what happened to the wake.

| Exit | Meaning |
|---|---|
| 0 | Filed and woken |
| 1 | Not filed |
| 2 | Wrong arguments |
| 4 | Filed, but no arm could be woken |

The button itself lives in each app (`report-problem.js`) and posts to that app's own endpoint.

Test: `bin/records/tests/test_report_problem.sh`.

## CHANGE LOG

- **2026-12-14** — written with the change it documents (PR #1183): the problem register's one door, its
  wake and the app button that posts to it.
