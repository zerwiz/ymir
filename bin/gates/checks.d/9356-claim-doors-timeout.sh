#!/usr/bin/env bash
# claim-doors-timeout — a slow home/claims ledger is bounded and names what it waits for (P-0107, P-0158).
gate claim-doors-timeout "claim.sh and claim-guard bound a slow home and say what they waited for" \
     bash "$ROOT/bin/agents/tests/test_claim_timeout.sh"
