#!/usr/bin/env bash
# test_finish_tells_var.sh — a finished errand tells the Vár seat directly through her room, without a pane read.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s — %s\n' "$1" "${2:-}"; }

unset BROKK_ROOT_OVERRIDE BROKK_STATE_OVERRIDE BROKK_MACHINE_STATE_DIR BROKK_HOME HERDR_PANE_ID \
  YMIR_ERRAND_ID YMIR_SMITH YMIR_HOME YMIR_STATE_DIR RODD_ARM_LEASE
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" RODD_ARM_LEASE="$T/state/.arm.lease"
mkdir -p "$YMIR_HOME/state" "$YMIR_STATE_DIR/rodd"
ROOM="$YMIR_STATE_DIR/rodd/room.jsonl"
printf 'pid=%s gen=1 mode=test role=pi session=none heartbeat=%s state=%s\n' "$$" "$(date +%s)" "$YMIR_STATE_DIR" >"$RODD_ARM_LEASE"
count() { [ -f "$ROOM" ] && wc -l <"$ROOM" | tr -d ' ' || printf '0'; }
last() { tail -n1 "$ROOM" 2>/dev/null; }

run_acclaim() {
  local sw="$1"; shift
  env YMIR_HOME="$YMIR_HOME" YMIR_STATE_DIR="$YMIR_STATE_DIR" RODD_ARM_LEASE="$RODD_ARM_LEASE" \
    YMIR_NO_INJECT=1 VEIL_ARM=off YMIR_AUTO_REVIEW=off YMIR_ACCLAIM_WELL=/bin/true YMIR_NOTIFY_VAR="$sw" \
    bash "$ROOT/bin/agents/eindri-acclaim.sh" "$@" 2>&1
}

before="$(count)"
out="$(run_acclaim on w-var --terminal failed --line "the test errand stopped")"; rc=$?
[ "$rc" = 0 ] && ok "the terminal act succeeds" || bad "the terminal act succeeds" "rc=$rc $(printf '%s' "$out" | tail -3)"
printf '%s' "$(last)" | grep -q '"from": "agent w-var' && ok "the terminal act tells Vár directly" || bad "the terminal act tells Vár directly" "$(last)"
printf '%s' "$(last)" | grep -qF 'errand w-var failed: the test errand stopped' && ok "the notice carries the verdict" || bad "the notice carries the verdict" "$(last)"
[ "$(count)" = "$((before + 1))" ] && ok "one line for one terminal word" || bad "one line for one terminal word" "before=$before after=$(count)"
printf '%s' "$out" | grep -q 'Rödd' && ok "the terminal act reports that Vár was told" || bad "the terminal act reports that Vár was told" "$out"
mid="$(count)"
out="$(run_acclaim on w-var --terminal failed --line "the test errand stopped")" || true
[ "$(count)" = "$mid" ] && ok "a repeated terminal act does not tell her twice" || bad "a repeated terminal act stays quiet" "$(last)"
out="$(run_acclaim off w-off --terminal failed --line "the switch is off")" || true
printf '%s' "$(last)" | grep -q 'w-off' && bad "YMIR_NOTIFY_VAR=off is the switch" "$(last)" || ok "YMIR_NOTIFY_VAR=off is the switch"

# the verdict and a pull request link ride the line on a done
out="$(run_acclaim on w-done --terminal done --line "done: fixed it — https://example.invalid/o/r/pull/9" --evidence true)" || true
printf '%s' "$(last)" | grep -qF 'https://example.invalid/o/r/pull/9' && ok "the pull request link travels to Vár" || bad "the pull request link travels to Vár" "$(last)"

# no arm held: the errand still closes, and the missing notice is said loudly
mv "$RODD_ARM_LEASE" "$RODD_ARM_LEASE.off"
before="$(count)"
out="$(run_acclaim on w-none --terminal failed --line "no arm")"; rc=$?
[ "$rc" = 0 ] && ok "no arm held does not fail the terminal act" || bad "no arm held does not fail the terminal act" "rc=$rc $(printf '%s' "$out" | tail -3)"
printf '%s' "$out" | grep -q 'the Vár seat was NOT told directly' && ok "and the missing notice is said loudly" || bad "the missing notice is said loudly" "$(printf '%s' "$out" | tail -3)"
[ "$(count)" = "$before" ] && ok "nothing is written when no arm is held" || bad "nothing written without an arm"
mv "$RODD_ARM_LEASE.off" "$RODD_ARM_LEASE"

printf 'finish-tells-var: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
