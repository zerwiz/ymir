#!/usr/bin/env bash
# problem-register-check.sh — the problem register's door refuses a rumour (plan 424's guard).
#
# Runs bin/records/problem.sh against a throwaway home (the real register is never read or written; the home door is
# a stub that records its calls) and goes red when:
#   (d) a row with no evidence is filed
#   and: a row with no owner is filed · an id is reused · state=guard is accepted while guard=none · an existing row
#   is rewritten or reordered by an add · N in the header is not the row count · a write skips the home door
#
#   bin/gates/checks/problem-register-check.sh
#   PROBLEM_DOOR=<path> bin/gates/checks/problem-register-check.sh   # another door (proving the guard red)
# Exit: 0 every case holds · 1 a case failed
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'problem-register-check.sh — the problem register door refuses a rumour (plan 424 guard).'; exit 0 ;; esac; fi
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
P="${PROBLEM_DOOR:-$ROOT/bin/records/problem.sh}"
T="$(mktemp -d "${TMPDIR:-/tmp}/problem-register-check.XXXXXX")"
trap 'rm -rf "$T"' EXIT
H="$T/home"; R="$H/hodd/reports/problems/demo.md"; mkdir -p "$(dirname "$R")"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/sync.log"\n' "$T" > "$T/sync"; chmod +x "$T/sync"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
door() { env -i PATH="$PATH" HOME="$T" YMIR_HOME="$H" PROBLEM_HOME_SYNC="$T/sync" bash "$P" "$@" 2>&1; }
cat > "$R" <<'X'
# The problem register — project demo (plan 424)

row[2]{id,found,where,what,evidence,owner,state,plan,guard}:
  "P-0001","2026-12-13","box","a first fault, with a comma","true","seat-a","open","424","none"
  "P-0002","2026-12-13","box","a second fault","false","seat-b","fixed","425","none"

## CHANGE LOG

- **2026-12-13** — opened.
X
rows_before="$(grep -E '^  "P-' "$R")"
n_rows() { grep -cE '^  "P-' "$R"; }

# (d) no evidence
out="$(door add demo --what "a rumour" --owner seat-a)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'refused.*evidence' && [ "$(n_rows)" = 2 ] && ok "(d) a row with no evidence is refused by name (exit $rc)" || no "(d) a row with no evidence was filed: rc=$rc — $out"
out="$(door add demo --what "a rumour" --owner seat-a --evidence "none")"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'refused.*evidence' && [ "$(n_rows)" = 2 ] && ok "(d) evidence 'none' is refused too" || no "(d) evidence 'none' was filed"

# no owner
out="$(door add demo --what "x" --evidence "true")"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'refused.*owner' && [ "$(n_rows)" = 2 ] && ok "a row with no owner is refused" || no "a row with no owner was filed: $out"

# reused id
out="$(door add demo --what "x" --evidence "true" --owner seat-a --id P-0002)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'refused.*P-0002' && [ "$(n_rows)" = 2 ] && ok "a reused id is refused" || no "a reused id was filed: $out"

# a good row: appended after the last row, nothing else moved, N true, the door used
: > "$T/sync.log"
out="$(door add demo --what "a real fault" --evidence "bin/x.sh --check" --owner seat-a --plan 424)"; rc=$?
[ "$rc" = 0 ] && grep -q '"P-0003",.*"a real fault","bin/x.sh --check","seat-a","open","424","none"' "$R" \
  && ok "a whole row is filed as P-0003" || no "a whole row: rc=$rc — $out"
[ "$(grep -E '^  "P-' "$R" | head -2)" = "$rows_before" ] && ok "the existing rows are untouched and in order" || no "an existing row moved or changed"
grep -q '^row\[3\]{' "$R" && ok "N in the header is 3" || no "header: $(grep '^row\[' "$R")"
grep -q '^begin$' "$T/sync.log" && grep -q '^ship .*hodd/reports/problems/demo.md$' "$T/sync.log" \
  && ok "the write went through the home door (begin, then ship of the register)" || no "home door calls: $(cat "$T/sync.log")"

# state=guard while guard=none
out="$(door move demo P-0003 --by seat-a --state guard)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'refused.*guard' && grep -q '"P-0003",.*"open","424","none"' "$R" && ok "state=guard with guard=none is refused" || no "guard with none accepted: $out"
out="$(door move demo P-0003 --by seat-a --state guard --guard "bin/gates/checks/x.sh")"; rc=$?
[ "$rc" = 0 ] && grep -q '"P-0003",.*"guard","424","bin/gates/checks/x.sh"' "$R" && grep -q 'problem.sh move: P-0003' "$R" \
  && ok "state=guard with a named guard moves the row in place and logs it" || no "guard move: rc=$rc — $out"
[ "$(grep -E '^  "P-' "$R" | sed -n 3p | cut -c1-10)" = '  "P-0003"' ] && ok "the moved row kept its place" || no "the moved row moved"
door check demo >/dev/null && ok "check reads the register whole" || no "check: $(door check demo)"

[ "$fail" = 0 ] && echo "problem-register-check: PASS" || echo "problem-register-check: FAIL"
exit "$fail"
