## agents · unversioned · 2026-12-25 — plan 441: the delivery-mode test builds its own world, whatever seat runs it

### Why

Plan 441 (worker boundaries enforced by hook) was already on main (b3487074e, via the candidate PR #1292): the
delivery mode in the errand record, the smith's `git` and `gh` shims, hooks seated at seat time, attribution stripped
in every repo, seat files rendered from the pin only, and the 20-brief role test. Checking each of the five items
found one gap. `bin/agents/tests/test_delivery_mode.sh` (gate `9365-delivery-mode`) failed five assertions when run
from inside a worker seat, because the seat exports `YMIR_DELIVERY_MODE`, `YMIR_ERRAND_ID` and `YMIR_SMITH`, and the
guard (rightly) lets that env win over a record. The gate also runs from worker seats (pre-push, the terminal act),
so it could turn red in the very place it protects.

### Now

- The test unsets the seat's errand env and the state-dir overrides before it builds its fixtures.
- A new case runs the guard against a fixture record with a hostile inherited seat env and expects the record's mode.

### Verified

`env YMIR_DELIVERY_MODE=push YMIR_ERRAND_ID=x YMIR_SMITH=x bash bin/agents/tests/test_delivery_mode.sh` passes; it
failed five assertions before. The four other plan 441 tests pass with and without worker env.

### Files

- `bin/agents/tests/test_delivery_mode.sh`
