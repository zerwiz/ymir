# The well sync tries the fetch again, and says why it failed

**Date:** 2026-12-11 · **Component:** time (council ruling of 2026-12-11, item 2)

## What was wrong

`well-vault-sync.sh` failed with only `fetch failed`. The machine had just woken: the missed job ran in the same second
as the resume, with the network still unreachable. The git error was thrown away.

## The fix

The fetch is tried six times, 15 seconds apart (`YMIR_WELL_FETCH_TRIES`, `YMIR_WELL_FETCH_WAIT`). A final failure
prints the last line git said.

## Proof

```
bash bin/time/tests/test_well_sync_own_path.sh
```

## CHANGE LOG

- **2026-12-11** — written by errand `council-fix-well-vault`.
