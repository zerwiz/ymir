# A record written during the pass does not hold the home clock

**Date:** 2026-12-14 · **Component:** vault (`bin/vault/home-sync-clock.sh`,
`bin/gates/tests/test_home_sync_clock.sh`)

## What was wrong

The clock commits the house's records, then fetches, then checks for dirty files. A record appended in between (the
runes, a message log) made it report `held` and exit 3, so the unit was `failed`.

## What changed

The last check does not count records. They are the next pass's commit. Any other dirty file still holds the clock.
A mail log with no redaction filter still holds it too.

## Proof

`bash bin/gates/tests/test_home_sync_clock.sh`: 13 passed, with a record appended during the fetch.
