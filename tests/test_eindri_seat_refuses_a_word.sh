#!/usr/bin/env bash
# test_eindri_seat_refuses_a_word.sh — a name is not an errand, and `list` is not a worker.
#
# The defect this pins (2026-12-09): the helm ran
#
#   bin/agents/eindri-seat.sh list
#
# meaning "show me the seats". `list` is the NAME argument of this door, so it
# seated a pi worker called `list` in a herdr pane with an empty brief — the
# worker read only the session head, and the request for a list cost a seat, a
# context and a model's money. Nothing refused it, because herdr-run.sh accepts
# an `eindri` call whose PROMPT is empty.
#
# So the door now answers that word with the seats (herdr-run.sh agent-status)
# and refuses any name that carries no task. Both are proven here without
# raising a seat: the refusal must exit 2, and neither path may print the seat
# receipt (`eindri[1]{name,pane,…}`) or record a tab.
#
# Usage: bash tests/test_eindri_seat_refuses_a_word.sh
# Exit: 0 pass · 1 fail
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
SEAT="$ROOT/bin/agents/eindri-seat.sh"
[ -x "$SEAT" ] || { printf 'fail: %s is not executable\n' "$SEAT"; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()   { printf 'ok   %s\n' "$1"; }
bad()  { printf 'FAIL %s\n' "$1"; fail=1; }

# A seat is what the door PRINTS on success: eindri[1]{name,pane,state,detail}
seated() { printf '%s' "$1" | grep -q 'eindri\[1\]{name,pane'; }

# 1. a bare word is refused, and the refusal says where the seats are
out="$(bash "$SEAT" prancetest 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "a name with no task exits 2" || bad "a name with no task exited $rc, not 2"
case "$out" in
  *"no brief"*) ok "the refusal names the missing brief" ;;
  *) bad "the refusal does not say what is missing: $out" ;;
esac
case "$out" in
  *"herdr-run.sh agent-status"*|*"agent-census.sh --digest"*) ok "the refusal names the doors that list seats" ;;
  *) bad "the refusal names no seat-listing door" ;;
esac
seated "$out" && bad "a refused call printed a seat receipt" || ok "a refused call raises no seat"

# 2. `list` answers with the seats — and still raises none
out2="$(bash "$SEAT" list 2>&1)"; rc2=$?
seated "$out2" && bad "eindri-seat.sh list seated a worker" || ok "eindri-seat.sh list raises no seat"
case "$out2" in
  *'herdr-run['*|*'herdr-agents['*|*'missing'*) ok "eindri-seat.sh list answers with who stands (exit $rc2)" ;;
  *) bad "eindri-seat.sh list answered with neither seats nor a stated reason: $out2" ;;
esac

# 3. the guards do not eat a real errand: a name WITH a task still reaches the door
#    (the door is shadowed by a stub so no pane is raised in a test)
mkdir -p "$TMP/seat" "$TMP/agents"
cp "$SEAT" "$TMP/agents/eindri-seat.sh"
cat >"$TMP/seat/herdr-run.sh" <<'EOF'
#!/usr/bin/env bash
printf 'stub-door: %s\n' "$*"
EOF
chmod +x "$TMP/seat/herdr-run.sh" "$TMP/agents/eindri-seat.sh"
out3="$(YMIR_SEAT_SETTLE=0 bash "$TMP/agents/eindri-seat.sh" myworker --role developer -- "fix the thing" 2>&1)"
case "$out3" in
  *"stub-door: eindri myworker --role developer -- fix the thing"*) ok "a real errand still reaches the door untouched" ;;
  *) bad "a real errand was mangled: $out3" ;;
esac

[ "$fail" = 0 ] && printf '\npass: a word is not an errand\n' || printf '\nfail: the word guard is wrong\n'
exit "$fail"
