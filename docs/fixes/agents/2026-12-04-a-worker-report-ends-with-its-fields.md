# A worker's report ends with its fields

**Date:** 2026-12-04 · **Component:** agents · **Found by:** plan 395 item 11

## What broke

Readers of a worker's report guessed: Sýn and the arm took the first `where:` line out of prose.

## The fix

`eindri-acclaim.sh` now ends a done, unproven, failed or needs-decision report with one fenced `json report` block built
from what the act measured: `version`, `status`, `where`, `pr`, `tests` (passed and failed evidence counts) and
`evidence` (each command and exit). `bin/agents/report_struct.py read` returns it; a report with no block is read the old
way and marked `legacy`. `config/report.schema.json` is the schema for readers outside Python. A failure to build the
block never stops the act. `problems()` (and so `report_struct.py check`) refuses exactly what the schema refuses: an
unknown field, a missing one, a boolean where a count belongs, and an extra key inside `tests` or `evidence`.

The night report's seat reader (`bin/day/night_seat.py`) now takes `where` and `pr` from the block, and falls back to
the first `where:` line only for a report written before it. It reads the block inline, because that file travels
alone over ssh to the other seats.

## The test

`bin/agents/tests/test_report_struct.sh` (22), including the real terminal act in a scratch repository and a check
that the schema file and `problems()` name the same closed shape. `bin/day/tests/test_night_report.py` (10) reads the
block before a stray `where:` line, and a legacy report the old way.

## Not done

Sýn's own view still shows no fields from the block; the night report is the first reader.

## CHANGE LOG

- 2026-12-04 — written with the fix.
- 2026-12-05 — the door agrees with the schema; the night report reads the block (judge, PR #1001).
