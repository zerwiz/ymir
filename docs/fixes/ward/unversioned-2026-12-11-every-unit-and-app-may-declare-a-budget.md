# Every unit and app may declare a budget, and the ceilings are shown before they are set

**Date:** 2026-12-11 · **Component:** ward · **Found by:** plan 409 §4.3–4.4 (the lean house)

## What broke

No unit and no app said how much memory and CPU it may use at rest. So nothing could tell a service that had grown
from one that was simply large. No unit sets `MemoryHigh` or `MemoryMax`, so one leak can take the whole box (the
night of 2026-11-14).

## The fix

- **The line.** `budget: { memory_mb: <MB>, idle_cpu_pct: <% of one core> }` may be written on any entry in
  `config/units.yaml` and in any app's `app.yaml`. The app-contract template and the register's header document it.
- **The reader.** `bin/ward/box_ledger.py` (`budget_rows`) reads both. An app's budget covers every unit it lists. A
  line that is not positive numbers under those two keys is named **invalid** and never applied. A unit or app with no
  line is reported as **no budget**, never guessed. The memory ledger's `budget` and `idle-burn` signals use it.
- **The view.** `bin/ward/box-watch.py budgets` lists every unit and app with its budget, "no budget" or "invalid". On
  heimdall today: 0 of 47 declare one. The round in plan 409 §5 sets them at the measured idle value plus headroom.
- **The ceilings, as a dry run only.** `bin/engine/units.sh ceilings` prints the `MemoryHigh` (2x) and `MemoryMax`
  (3x) each unit would carry from its budget, and "no budget, so no ceiling" for the rest. It writes nothing. Whether
  systemd may stop a house service at three times its budget is the Allfather's answer to plan 409 question 2.

## The test

`bin/ward/tests/test_box_ledger.sh` §10, all passed: a unit's line, an app's line covering its units, "no budget", an
invalid line named and never applied, the ceilings at 2x and 3x, and no unit file written. `bin/engine/tests/test_units.sh`
and `bin/ward/tests/test_box_watch.sh` still pass.

## CHANGE LOG

- 2026-12-11 — written with the fix (plan 409 §6 step 3, reading and dry run only).
