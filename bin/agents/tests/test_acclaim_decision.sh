#!/usr/bin/env bash
# test_acclaim_decision.sh — a worker's question goes through the decisions ledger before anyone is woken (plan 388).
#   answered in the ledger → handed back to the worker, marked on its question shelf
#   open in the ledger     → the errand joins the decision's blocks
#   new, with recommend/why → recorded as a new decision
#   new, with neither      → not recorded; the line says why
# Hermetic: a temp state shelf; no reply, well, review or Veil door is reached.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
pass=0; fail=0
ok()  { printf '  PASS %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -4)"; fail=$((fail + 1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
st="$T/state"; mkdir -p "$st/eindri-questions"
for id in q1 q2 q3 q4; do printf 'mode=local-only\n' >"$st/$id.meta"; done
D=(env "YMIR_STATE_DIR=$st" "DECISION_ANSWER_DOOR=$T/none" "DECISION_TELL_DOOR=$T/none" bash "$root/bin/agents/decision.sh")
A=(env "BROKK_STATE_OVERRIDE=$st" YMIR_AUTO_REVIEW=off YMIR_NO_INJECT=1 YMIR_REPLY_AUTO=0 VEIL_PR_CHECKS=off
   "YMIR_ACCLAIM_WELL=$T/no-well" "VEIL_TELL_DOOR=$T/none" "VEIL_PANE_DOOR=$T/none" "VEIL_REPLY_DOOR=$T/none"
   bash "$root/bin/agents/eindri-acclaim.sh")
echo "test_acclaim_decision"
"${D[@]}" ask "Which port should the hall use?" --recommend "8787" --why "the documented default" >/dev/null 2>&1
"${D[@]}" answer D-0001 "8787" --word "the operator, in a test" >/dev/null 2>&1
"${D[@]}" ask "May the judge merge batches?" --recommend "yes" --why "one gate run" >/dev/null 2>&1

out="$("${A[@]}" q1 --terminal needs-decision --line "Which port should the hall use?" 2>&1)"
printf '%s' "$out" | grep -q 'D-0001 is already answered' && grep -q 'ledger: D-0001 — answered already' "$st/eindri-questions/q1.md" \
  && ok "an answered decision is handed back, and the operator is not asked again" || bad "answered" "$out"
out="$("${A[@]}" q2 --terminal needs-decision --line "May the judge merge batches?" 2>&1)"
printf '%s' "$out" | grep -q 'D-0002 is already open' && "${D[@]}" show D-0002 2>/dev/null | grep -q q2 \
  && ok "an open decision gains the errand among those it blocks" || bad "open" "$out $("${D[@]}" show D-0002 2>&1)"
printf 'Should the clips render at 24 fps?\nrecommend: 24\nwhy: the stills were cut for 24\n' >"$st/eindri-questions/q3.md"
out="$("${A[@]}" q3 --terminal needs-decision --line "Should the clips render at 24 fps?" 2>&1)"
printf '%s' "$out" | grep -q 'recorded as D-0003' && ok "a new question with recommend and why is recorded" || bad "new" "$out"
out="$("${A[@]}" q4 --terminal needs-decision --line "What colour is the door?" 2>&1)"
printf '%s' "$out" | grep -q 'not in the ledger' && [ ! -e "$st/D-0004.decision" ] \
  && ok "a question with no recommendation is not recorded, and the line says so" || bad "no recommendation" "$out"
tail -n1 "$st/q4.status" | grep -q '^needs-decision: ' && ok "the question still lands on its status line and shelf" || bad "status"
printf 'test_acclaim_decision: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
