#!/usr/bin/env bash
# card:
#   id: plan-440-secrets
#   does: gate P-0105/P-0183 — no secrets door prints a value; session scan; Eir secrets-perms
#   when: CI; plan 440 proof
#   run: bin/gates/checks.d/9364-plan-440-secrets.sh
#   effect: read
# end card
# plan-440-secrets — P-0105/P-0183 (plan 440 items 1 and 3): no door prints a value; config perms.
gate plan-440-secrets "no secrets door prints a value and config perms are checked (P-0105, P-0183)" \
  bash -c '
    t="$1/bin/vault/tests/test_no_door_prints_a_value.sh"
    [ -r "$t" ] || t="$1/bin/vault/tests/test_no_door_prints.sh"
    if [ -r "$t" ]; then bash "$t" || exit 1; else echo "SKIP: the P-0105 door test is not in this checkout (it rides its own branch)"; fi
    bash "$1/bin/agents/tests/test_secrets_perms.sh" || exit 1
    bash "$1/bin/vault/tests/test_session_secret_scan.sh" || exit 1
  ' _ "$ROOT"
