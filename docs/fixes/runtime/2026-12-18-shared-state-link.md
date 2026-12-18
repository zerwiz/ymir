# Runtime state stays shared across checkouts

A first Runes append could make a real `state` directory in an unseated checkout.
That separated the lock from the ledger's other writers. Release adoption could then
move or discard the local copy when a shared directory already existed.

The writer now uses the configured operator state directly. Startup, installation,
updates and releases share a non-replacing link check. It rejects conflicting entries,
and updates reject commits that would overwrite the ignored path. Pruning keeps a
release with conflicting state. No conflict is merged automatically.

## Verification

Run `bash bin/vault/tests/test_state_link.sh` and `bash bin/gates/tests/test_pin_refresh.sh`.
The fixtures check first write, concurrent starts, conflicting records, refresh, activation
and retention. They compare original file bytes, link targets and lock identity.

## CHANGE LOG

- **2026-12-18** — Runtime maintenance. Documented the shared state guard and its tests.
