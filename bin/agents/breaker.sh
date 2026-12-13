#!/usr/bin/env bash
# breaker.sh — the circuit breaker every loop shares (plan 304 phase 4).
# card:
#   id: loop-breaker
#   does: stop a loop that repeats itself, spends too much or tries one goal too often, and keep side effects to once
#   when: a loop keeps retrying; a double comment or merge; why did a loop end; loop cost cap
#   run: bin/agents/breaker.sh report
#   effect: write
#   test: bin/agents/tests/test_breaker_doors.sh
# end card
#
#   breaker.sh key claim|done|release <key>     0 yours · 10 already done (no-op) · 11 in flight
#   breaker.sh attempt <loop> <goal>            12 once the 3 attempts are spent (ends escalated, one wake)
#   breaker.sh budget <loop>                    13 over the loop's daily cost cap
#   breaker.sh errand <id> --worktree <dir>     14 the same tool call 3 times in a row · 13 over budget
#   breaker.sh end <loop> <goal> success|no-op|blocked|budget|escalated
#   breaker.sh reset <goal> · report [--days N]
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'breaker.sh — the circuit breaker every loop shares (plan 304 phase 4).'; exit 0 ;; esac; fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PYTHONPATH="$ROOT/src${PYTHONPATH:+:$PYTHONPATH}" exec python3 -m ymir_runtime.breaker "$@"
