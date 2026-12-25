#!/usr/bin/env bash
# test_pi_seat_names.sh — a pi seat wears one name: tab label, pane label and herdr agent are all
# eindri:<name> (plan 460), while the bare name still keys its seat dir and its watch.
#
# Fake herdr; no real pane, model or watch is touched.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n     %s\n' "$1" "${2:-}"; }
has() { if grep -qF -- "$1" "$T/calls"; then ok "$2"; else bad "$2" "want '$1' in: $(tr '\n' '|' <"$T/calls")"; fi; }

mkdir -p "$T/bin" "$T/state"
cat >"$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$1 $2" in
  "tab create") echo '{"result":{"tab":{"tab_id":"w1:t7"},"root_pane":{"pane_id":"w1:p7"}}}' ;;
  "pane split") echo '{"result":{"pane":{"pane_id":"w1:p8"}}}' ;;
esac
exit 0
S
chmod +x "$T/bin/herdr"
export CALLS="$T/calls" XDG_STATE_HOME="$T/state" HERDR_ENV=1 PATH="$T/bin:$PATH"
# never arm a real watch: eindri-watch writes the home's own procevent state (measured: it armed when-sindri)
export PI_SEAT_NO_WATCH=1

out="$(cd "$T" && bash "$ROOT/bin/pi/pi-seat.sh" --tab --main -n sindri -p stand-in -m model-x --task "forge it" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && ok "pi-seat seats" || bad "pi-seat seats" "$out"
has 'tab create --cwd' "a tab is opened"
has '--label eindri:sindri' "the tab label is eindri:<name>"
has 'agent start eindri:sindri' "the herdr agent is started as eindri:<name>"
has 'pane rename w1:p7 eindri:sindri' "the pane label carries the same name"
has 'agent prompt eindri:sindri' "the first task reaches the named agent"
grep -qF -- 'pi:sindri' "$T/calls" && bad "the old pi:<name> label is gone" "$(cat "$T/calls")" || ok "the old pi:<name> label is gone"
case "$out" in *'"eindri:sindri","w1:p7"'*) ok "the seat reports its name and pane" ;; *) bad "the seat reports its name and pane" "$out" ;; esac
grep -qF -- "$T/state/ymir/seats/sindri" "$T/calls" && ok "the bare name still keys the seat dir" || bad "the bare name still keys the seat dir" "$(cat "$T/calls")"

printf '\ntest_pi_seat_names: %s ok, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
