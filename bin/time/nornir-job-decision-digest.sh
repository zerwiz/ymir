#!/usr/bin/env bash
# nornir-job-decision-digest.sh — ONE Telegram digest a day: the decisions waiting on the operator, ranked, with buttons.
#
# The decisions ledger keeps every machine's open decisions (bin/agents/decision.sh). Plan 447: a per-decision
# message for every new question woke him all day; the daily digest is the one line, carrying the head's top five
# (blocks a worker, security, money, then age) and a button per decision. The rest wait in the ledger without
# waking anyone. Plan 447, P-0055 (approval buttons are fed by nothing).
#
#   bin/time/nornir-job-decision-digest.sh               send today's digest once (marker: state/.decision-digest)
#   bin/time/nornir-job-decision-digest.sh --dry-run     print the message and buttons, send nothing
#   bin/time/nornir-job-decision-digest.sh --force       send again today (a test)
#   bin/time/nornir-job-decision-digest.sh --now DATE    judge the day by this date (a fixture)
#
# Exit: 0 sent, skipped or nothing open · 1 could not deliver · 2 usage.
# card:
#   id: decision-digest
#   name: Urðr
#   does: send one daily Telegram digest of the top five open decisions, each with a button
#   when: send the daily decision digest; show the decisions waiting on the operator
#   run: bin/time/nornir-job-decision-digest.sh --dry-run
#   effect: read, write, network
#   test: bin/agents/tests/test_decision.sh
# end card
set -u
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SELF_DIR/../.." && pwd)"
exec bash "$ROOT/bin/agents/decision.sh" digest "$@"
