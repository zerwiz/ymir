# No door prints a value, and a transcript or scratch file is scanned at session end (plan 440 item 1)

The secrets door's no-value test (P-0105) rides its own branch; this change puts it in a gate
(`bin/gates/checks.d/9364-plan-440-secrets.sh`) and adds the second half of the class fix:

- `bin/gates/guards/secret-guard.sh --session-scan` scans the session transcript and recent scratch files for a
  key-shaped string or a value from the home's plaintext secret shelf, printing only the path and shape, never
  the value (`bin/vault/session_scan.py`).
- `.claude/hooks/session-end-secret.sh` runs that scan on the `SessionEnd` event, logs a hit to the seat state
  and never blocks the session end; `bin/seat/harness-extensions-install.sh` wires the hook.
- `bin/vault/tests/test_session_secret_scan.sh` proves a transcript hit, a scratch-file hit, a key-shaped token,
  a clean session and the hook log.

P-0104 and P-0105 rotation remains the operator decision D-0055.
