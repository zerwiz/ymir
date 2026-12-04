# A worker's report ends with its fields

**Date:** 2026-12-04 · **Component:** agents · **Found by:** plan 395 item 11

## What broke

Readers of a worker's report guessed: Sýn and the arm took the first `where:` line out of prose.

## The fix

`eindri-acclaim.sh` now ends a done, unproven, failed or needs-decision report with one fenced `json report` block built
from what the act measured: `version`, `status`, `where`, `pr`, `tests` (passed and failed evidence counts) and
`evidence` (each command and exit). `bin/agents/report_struct.py read` returns it; a report with no block is read the old
way and marked `legacy`. `config/report.schema.json` is the schema for readers outside Python. A failure to build the
block never stops the act.

## The test

`bin/agents/tests/test_report_struct.sh` (14), including the real terminal act in a scratch repository.

## CHANGE LOG

- 2026-12-04 — written with the fix.
