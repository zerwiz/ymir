#!/usr/bin/env bash
# nornir-job-decision-sweep.sh — the daily ledger sweep (plan 447).
#
# Applies a due reversible decision's recommendation on its default-on date, recording "applied by default", and
# closes a decision whose plan is built, shipped, done or retired with a pointer to the plan. Money, secrets, a
# public repository, another person and anything not marked reversible never default.
#
#   bin/time/nornir-job-decision-sweep.sh               apply due defaults and close built/retired plans
#   bin/time/nornir-job-decision-sweep.sh --dry-run     print what would move, write nothing
#   bin/time/nornir-job-decision-sweep.sh --now DATE    judge the day by this date (a fixture)
#
# Exit: 0 swept · 1 a defaulted answer could not reach a blocked errand · 2 usage.
# card:
#   id: decision-sweep
#   name: Urðr
#   does: apply due reversible defaults and close decisions whose plan is built or retired
#   when: sweep the decisions ledger; apply a decision's default; close a built plan's decision
#   run: bin/time/nornir-job-decision-sweep.sh --dry-run
#   effect: read, write
#   test: bin/agents/tests/test_decision.sh
# end card
set -u
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SELF_DIR/../.." && pwd)"
exec bash "$ROOT/bin/agents/decision.sh" sweep "$@"
