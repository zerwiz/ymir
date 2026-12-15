# Home: the door token is read once per pass and begin stays flat (P-0030, P-0127)

**2026-12-15 — plan 448 / P-0030, P-0127.** The home door's token cache from #1192 had no regression test of its own,
and its batched `begin` needed a row in the new fork budget so the per-file git storm cannot return.

### What changed

- `tests/core/test_homedoor_token_once.py` proves `client.ward_header` calls the ward (the one vault read) once for
  every request in one pass.
- `config/fork-budget.yaml` adds the `home-door-begin` row: a seat holding N files and 10N files makes the same number
  of process creations through `Seat.sync()` (17→17). The existing `tests/core/test_homedoor_calls.py` still proves
  the git call count is equal for 2 and 40 files.

### Test

`uv run --quiet --frozen --project . pytest tests/core/test_homedoor_token_once.py tests/core/test_homedoor_calls.py
-q` (4 passed); `bash bin/gates/forkcount.sh --row home-door-begin` PASS.

### Files

`tests/core/test_homedoor_token_once.py`, `.agents/config/fork-budget.yaml`,
`bin/gates/tests/forkcount/fixtures/homedoor.py`, `bin/gates/tests/forkcount/homedoor_probe.py`
