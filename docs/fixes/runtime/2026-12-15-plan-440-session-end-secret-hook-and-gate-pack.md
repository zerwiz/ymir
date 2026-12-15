# The session-end secret hook and the gate pack carry plan 440's wards

`.claude/hooks/session-end-secret.sh` is wired as a `SessionEnd` hook by
`bin/seat/harness-extensions-install.sh`, and `bin/gates/pack/tree/.githooks/pre-push` calls `branch-guard.sh`
with the pushed refs before `run-gates.sh`, so the outbound check (identity, keystore, deny list) runs in every
app repository that carries the gate pack. `bin/gates/pack/files.txt` now seats `branch-guard.sh`.

Tests: `bin/vault/tests/test_session_secret_scan.sh`, `bin/gates/tests/test_branch_guard_outbound.sh` and
`bin/gates/tests/test_gate_pack.sh` (through the contract gate).
