#!/usr/bin/env bash
# test_mode_guard.sh — a worker's mode on two axes (plan 395 item 10).
#   review and research write nothing but their own report, whatever the permission mode says;
#   plan writes only the plan; build edits freely in dont-ask and is asked in ask;
#   a bad mode is refused with the words that name the choices; eindri-start validates before it seats anything.
set -u
ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")")")"
G="$ROOT/bin/agents/mode-guard.sh"
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
verdict() {  # <label> <wanted exit> <wanted word> <args...>
  local label="$1" want="$2" word="$3"; shift 3
  local out rc; out="$(bash "$G" check "$@" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && [ "${out%%:*}" = "$word" ]; then ok "$label"; else bad "$label" "rc=$rc out=$out"; fi
}

verdict "review may edit its own report" 0 allow review dont-ask edit eindri-reports/t1.md
verdict "review may not edit code, even with dont-ask" 3 refuse review dont-ask edit src/app.py
verdict "research may not edit code" 3 refuse research auto-edit edit bin/tool.sh
verdict "research may write its report" 0 allow research auto-edit edit report
verdict "plan writes only the plan" 3 refuse plan dont-ask edit src/app.py
verdict "plan may write a plan file" 0 allow plan dont-ask edit plans/395.md
verdict "build edits are asked in ask mode" 1 ask build ask edit src/app.py
verdict "build edits are free in auto-edit" 0 allow build auto-edit edit src/app.py
verdict "build shell is asked in auto-edit" 1 ask build auto-edit shell
verdict "build shell is free in dont-ask" 0 allow build dont-ask shell
verdict "a review's shell is asked even in dont-ask" 1 ask review dont-ask shell
verdict "reading is open everywhere" 0 allow review ask read
verdict "an unknown action is refused" 3 refuse build ask format-disk
verdict "an unknown work mode is refused" 3 refuse wizard ask edit x

out="$(bash "$G" brief review ask)"
case "$out" in *"writes nothing but its own report"*"every change is asked first"*) ok "the brief paragraph names both axes" ;; *) bad "brief" "$out" ;; esac
out="$(bash "$G" brief wizard ask)"; rc=$?
[ "$rc" = 2 ] && case "$out" in *"plan build review research"*) ok "a bad --work names the choices" ;; *) bad "choices" "$out" ;; esac || bad "bad work rc" "$rc $out"

# eindri-start refuses a bad mode before it seats or writes anything
out="$(bash "$ROOT/bin/agents/eindri-start.sh" "look at it" --work wizard --dry-run 2>&1)"; rc=$?
[ "$rc" = 2 ] && case "$out" in *"--work must be one of"*) ok "eindri-start refuses a bad mode, exit 2" ;; *) bad "start msg" "$out" ;; esac || bad "start rc" "$rc $out"
out="$(bash "$ROOT/bin/agents/eindri-start.sh" "look at it" --perm yolo --dry-run 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "eindri-start refuses a bad --perm" || bad "perm rc" "$rc $out"

[ "$fail" = 0 ] && printf 'test_mode_guard: all passed\n' || { printf 'test_mode_guard: FAILED\n'; exit 1; }
