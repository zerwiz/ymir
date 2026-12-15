#!/usr/bin/env bash
# test_herdr_passes_the_pin.sh — every pane herdr seats states the pin for its child (plan 435 item 2; P-0171).
#
# The herdr server is long-lived and keeps the `BROKK_HOME`/`BROKK_ROOT_OVERRIDE` of the profile it was
# started from. On the heart it carried `BROKK_ROOT_OVERRIDE=~/ymir`, so every judge and rework pane
# resolved the runtime from a working tree. The server's environment is not what this door can change; the
# pane it creates is. A fake herdr records every argument, and the door must pass the pin and the home.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
RUN="$ROOT/bin/seat/herdr-run.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/pin/bin/pi" "$T/home/config" "$T/state"
# an arm-pin-lib in the pin is not read by herdr-run (it reads its own tree's lib); the env is resolved
# through YMIR_RUNTIME_DIR, which is what a seat sets when it names a pin.
cp "$ROOT/bin/pi/arm-pin-lib.sh" "$T/pin/bin/pi/arm-pin-lib.sh"
cat >"$T/bin/herdr" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CALLS"
case "$1 ${2:-}" in
  "status --json") echo '{"server":{"running":true,"compatible":true}}' ;;
  "workspace list") echo '{"result":{"workspaces":[{"workspace_id":"wA","label":"arm","active_tab_id":"wA:t0"}]}}' ;;
  "pane current") echo '{"result":{"pane":{"pane_id":"wA:p0","workspace_id":"wA"}}}' ;;
  "tab create") echo '{"result":{"tab":{"tab_id":"wA:t1"},"root_pane":{"pane_id":"wA:p9"}}}' ;;
  "pane split") echo '{"result":{"pane":{"tab_id":"wA:t0","pane_id":"wA:p8"}}}' ;;
  "pane run") exit 0 ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$T/bin/herdr"
export T CALLS="$T/calls" PATH="$T/bin:$PATH" HDR="$T/bin/herdr"
export HOME="$T/home" YMIR_HOME="$T/home" YMIR_RUNTIME_DIR="$T/pin" YMIR_STATE_DIR="$T/state"
export HERDR_ENV=1 HERDR_PANE_ID=wA:p0 HERDR_WORKSPACE_ID=wA YMIR_HERDR_PANES=1
: >"$CALLS"
out="$(bash "$RUN" run step -- true 2>&1)" || no "run failed: $out"
grep -q -- "--env BROKK_ROOT_OVERRIDE=$T/pin" "$CALLS" \
  && ok "the pane is told the pin, not the server's inherited tree" \
  || no "the pin was not passed: $(tr '\n' ' ' <"$CALLS")"
grep -q -- "--env BROKK_HOME=$T/home" "$CALLS" \
  && ok "the pane is told the home" || no "the home was not passed: $(tr '\n' ' ' <"$CALLS")"
[ "$fail" = 0 ] && echo "test_herdr_passes_the_pin: PASS" || echo "test_herdr_passes_the_pin: FAIL"
exit "$fail"
