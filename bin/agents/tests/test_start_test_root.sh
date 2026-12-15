#!/usr/bin/env bash
# test_start_test_root.sh — a test may not seat a real worker: YMIR_TEST_ROOT fences eindri-start (plan 445, P-0114).
#
#   · with YMIR_TEST_ROOT set and the target folder outside it  → exit 3, no backend asked, no brief written
#   · with the target folder inside the fixture                 → the guard passes and the seat road is reached
#   · --dry-run seats nothing and is not refused by the guard
#
# FENCED: a scratch HOME and state, a fake herdr/tmux that only records. No real pane, seat or home is touched.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok()  { printf 'ok   %s\n' "$1"; }
bad() { fail=1; printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$(printf '%s' "$2" | tail -5)"; }

while IFS= read -r v; do unset "$v"; done < <(env | sed -n 's/^\(\(YMIR\|BROKK\|HERDR\|HERMES\|FLEET\)[A-Z0-9_]*\)=.*/\1/p')
unset TMUX
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" XDG_CONFIG_HOME="$T/home/.config" YMIR_HOME="$T/home/ymir"
export YMIR_STATE_DIR="$YMIR_HOME/state" YMIR_DATA_DIR="$YMIR_HOME/hodd/data" YMIR_SETTINGS_DIR="$YMIR_HOME/config"
export YMIR_NO_INJECT=1 YMIR_CLAIMS=off YMIR_ENGINE=off YMIR_GOVERNOR=off YMIR_AGENT_SCOPE=0 YMIR_DISPATCH_NO_HELM=1
export YMIR_ACCLAIM_WELL=/bin/true WELL_BRIEF_DOOR=/bin/true YMIR_AUTO_REVIEW=off YMIR_SEAT_SETTLE=1
mkdir -p "$YMIR_STATE_DIR" "$YMIR_DATA_DIR" "$YMIR_SETTINGS_DIR" "$XDG_CONFIG_HOME" "$T/bin" "$T/fixture/proj" "$T/outside"
CALLS="$T/calls"; export CALLS
for tool in herdr tmux; do
  printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 1\n' "$tool" "$CALLS" >"$T/bin/$tool"
  chmod +x "$T/bin/$tool"
done
export PATH="$T/bin:$PATH"

out="$(cd "$T/outside" && YMIR_TEST_ROOT="$T/fixture" timeout 30 bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
if [ "$rc" = 3 ] && printf '%s' "$out" | grep -q 'YMIR_TEST_ROOT'; then ok "outside the fixture is refused (exit 3) and names the guard"; else bad "outside the fixture was not refused (rc $rc)" "$out"; fi
[ ! -e "$CALLS" ] && ok "no backend was asked" || bad "a backend was asked" "$(cat "$CALLS")"
[ ! -e "$YMIR_STATE_DIR/eindri-briefs" ] && ok "no brief or claim was written" || bad "a brief was written" "$(ls "$YMIR_STATE_DIR/eindri-briefs" 2>/dev/null)"

: >"$CALLS"
out="$(cd "$T/fixture/proj" && YMIR_TEST_ROOT="$T/fixture" timeout 30 bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
if [ -s "$CALLS" ]; then ok "inside the fixture reaches the seat road"; else bad "inside the fixture did not reach a backend (rc $rc)" "$out"; fi

out="$(cd "$T/outside" && YMIR_TEST_ROOT="$T/fixture" timeout 30 bash "$ROOT/bin/agents/eindri-start.sh" "plan it" --dry-run --kind pi --pane 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "--dry-run seats nothing and is not refused by the guard" || bad "--dry-run was refused (rc $rc)" "$out"

[ "$fail" = 0 ] && printf 'test_start_test_root: all assertions pass\n'
exit "$fail"
