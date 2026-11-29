#!/usr/bin/env bash
# decision.sh — a decision is asked once: the ledger on Urðr's store (plan 388). Verbs in the header of decision.py.

# card:
#   id: decision-ledger
#   name: Urðr
#   does: look up, record and answer a decision so it is asked only once
#   when: ask the operator a question; has this been decided; need a decision; record an answer
#   run: bin/agents/decision.sh check "<question>"
#   effect: read, write
#   test: bin/agents/tests/test_decision.sh
#   mcp: ymir_pending
# end card
set -u
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${DECISION_STATE:-}" ] && [ -z "${YMIR_STATE_DIR:-}" ]; then
  # shellcheck disable=SC1091
  . "$HERE/../vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir YMIR_STATE_DIR 2>/dev/null
  export YMIR_STATE_DIR
fi
exec python3 "$HERE/decision.py" "$@"
