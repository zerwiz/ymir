**Component:** home (`ymir/homedoor/`, `bin/vault/`, `bin/gates/guards/home-write-guard.sh`)

**What changed:** a stale write is re-based on the heart's newest copy by a clean three-way merge and sent again (up to three tries); a real conflict still waits in `refused/` with its reason. The seat's queue state now lives visibly at `$YMIR_HOME/state/home-queue`, and a queued answer says "QUEUED, not saved". A home pre-commit/commit-msg guard (`home-write-guard.sh`, seated by `hoard-guard.sh --install` and `home-sync.sh setup`) refuses a commit written outside the door, names the owner of each staged path from `bin/vault/home-writers.yaml`, refuses a retired lock/save path, and refuses a bare tracked deletion. `home-sync.sh` and the home clock stamp their commits (`Home-Sync:`, `Home-Clock:`). The clock's held head names the cause, threshold and first path when more than `HOME_SYNC_HOLD_N` (default 20) files wait and tells the arm once. Retired `hodd/saves/assistant/` and lock paths are never held, are archived once to `state/retired/`, and are not restored by a refresh.

**Why:** plan 442 (the home has one writer and holds no runtime) closes P-0013, P-0020, P-0094, P-0154 and P-0197's held-flood.

**Tests:** `tests/core/test_homedoor.py` (`test_a_stale_write_that_merges_cleanly_is_rebased_and_ships`, `test_the_queue_state_is_visible_in_the_home`, `test_retired_saves_and_runtime_locks_are_not_held_and_are_archived`), `bin/vault/tests/test_home_write_guard.sh`, `bin/vault/tests/test_clock_hold_guard.sh`.

**Source:** plan 442; P-0013, P-0020, P-0094, P-0154, P-0197.
