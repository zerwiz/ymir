#!/usr/bin/env bash
# review-stale-claim — a dead seat cannot hold a judge.
#
# MEASURED 2026-12-04: PR #993 sat green for two hours because its review claim was held by a seat whose last
# heartbeat was 2h02m old on a machine that was offline. claim.sh offered the claim as STALE and the review spine
# stopped at the offer, so the door that seats a judge refused to seat one — politely, forever. The spine now
# adopts a stale offer deliberately and still never steals a live one. A test no gate calls is a test nobody runs.
gate review-stale-claim "a dead seat's stale judge claim is adopted, and a live one still stands the seat down" \
     bash "$ROOT/bin/agents/tests/test_review_stale_claim.sh"
