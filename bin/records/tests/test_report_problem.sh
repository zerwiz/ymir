#!/usr/bin/env bash
# report-problem.sh: one act files a register row and wakes the arm; no arm is said, never swallowed.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/hodd/identity" "$T/home/hodd/reports/problems"
printf 'seats:\n  %s:\n    primary: Seatholder\n' "$(hostname -s)" >"$T/home/hodd/identity/seats.yaml"
printf 'exit 0\n' >"$T/sync.sh"
printf 'printf "%%s\\n" "$*" >>%s\n' "$T/woke" >"$T/arm.sh"
printf 'exit 3\n' >"$T/noarm.sh"
export YMIR_HOME="$T/home" PROBLEM_HOME_SYNC="$T/sync.sh" REPORT_ARM="$T/arm.sh" REPORT_ARM_SEND="$T/noarm.sh"
fails=0
ok() { if eval "$1"; then echo "ok   $2"; else echo "FAIL $2"; fails=1; fi; }
REG="$T/home/hodd/reports/problems/ymir.md"

out="$(bash "$ROOT/bin/records/report-problem.sh" --page Alarms --who Op --text $'the row does "nothing"\non tap' 2>&1)"; rc=$?
ok '[ "$rc" = 0 ]' "a report is filed and the arm woken (rc $rc: $out)"
ok 'grep -q "filed P-0001" <<<"$out"' "the id is said"
ok 'grep -q "Seatholder" "$REG" && grep -q "on tap" "$REG"' "the row carries the words on one line and the seat owns it"
ok 'grep -q "P-0001" "$T/woke"' "the wake names the row"
REPORT_ARM="$T/noarm.sh" bash "$ROOT/bin/records/report-problem.sh" --page Alarms --text "again" >"$T/o" 2>&1; rc=$?
ok '[ "$rc" = 4 ] && grep -q "no arm could be woken" "$T/o" && grep -q "again" "$REG"' "with no arm the row is still filed and the miss is said (rc $rc)"
bash "$ROOT/bin/records/report-problem.sh" --page Alarms --text "  " >/dev/null 2>&1; rc=$?
ok '[ "$rc" = 2 ]' "an empty report is refused"
exit "$fails"
