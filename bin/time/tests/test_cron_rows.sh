#!/usr/bin/env bash
# test_cron_rows.sh — a shipped job is scheduled in the home, or declined there by name (bin/time/cron-rows.sh).
# Scratch files only.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_CRON_SHIPPED="$T/shipped" YMIR_CRON_FILE="$T/mine"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
door() { bash "$ROOT/bin/time/cron-rows.sh" "$@" 2>&1; }

cat >"$T/shipped" <<'R'
# a comment
@heart 06:30 bin/day/report.sh
@dev 06:50 bin/day/report.sh --fallback
@every:1 bin/agents/retry.sh retry
@heart Mon 09:30 bin/records/audit.sh watch --notify
@dev 10:00 bin/board.sh moves
@dev 17:00 bin/board.sh groom
R
cat >"$T/mine" <<'R'
@heart 05:00 bin/day/report.sh --repo o/r
# @dev 06:50 bin/day/report.sh --fallback --repo o/r
@every:5 bin/agents/retry.sh retry
# declined: bin/board.sh moves — it acts on other people's cards
# declined: bin/board.sh groom
R
out="$(door check)"; rc=$?
[ "$rc" = 1 ] && ok "check fails while a shipped row is owed" || no "rc=$rc: $out"
case "$out" in *'"bin/day/report.sh","'*) no "a role, time or extra argument of the home's made a row owed" ;; *) ok "the home chooses time, role and extra arguments" ;; esac
case "$out" in *'bin/day/report.sh --fallback","commented out, not declined'*) ok "a commented row is not a declined one" ;; *) no "commented: $out" ;; esac
case "$out" in *'bin/records/audit.sh watch --notify'*) ok "a missing row is named" ;; *) no "missing: $out" ;; esac
case "$out" in *'board.sh moves'*) no "a declined row is still owed" ;; *) ok "a row declined with a reason is settled" ;; esac
case "$out" in *'board.sh groom'*) ok "a decline with no reason does not count" ;; *) no "bare decline: $out" ;; esac

door seat --dry-run >/dev/null; [ "$(grep -c audit "$T/mine")" = 0 ] && ok "a dry run writes nothing" || no "dry run wrote"
door seat >/dev/null
grep -qxF '@heart Mon 09:30 bin/records/audit.sh watch --notify' "$T/mine" && ok "seat appends the row as shipped" || no "not seated"
grep -q '^@dev 06:50' "$T/mine" && no "seat overrode a commented row" || ok "seat leaves a commented row alone"
before="$(cat "$T/mine")"; door seat >/dev/null
[ "$before" = "$(cat "$T/mine")" ] && ok "seating twice changes nothing" || no "not idempotent"

YMIR_CRON_FILE="$T/none" door check >/dev/null && ok "a machine with no home schedule owes nothing" || no "no home"
[ "$fail" = 0 ] && printf 'PASS test_cron_rows\n'
exit "$fail"
