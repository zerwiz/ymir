#!/usr/bin/env bash
# never-say-guard — secrets and addresses are withheld, ordinary speech passes, no list holds everything (plan 390).
gate never-say-guard "the outbound guard withholds secrets and addresses, passes ordinary speech, and holds with no list" \
     python3 "$ROOT/systems/skirnir/tests/test_outbound_guard.py"
