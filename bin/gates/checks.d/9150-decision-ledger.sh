#!/usr/bin/env bash
# decision-ledger — a decision is asked once (plan 388).
gate decision-ledger "a recorded decision is answered or pointed at, never filed twice" \
     bash "$ROOT/bin/agents/tests/test_decision.sh"
