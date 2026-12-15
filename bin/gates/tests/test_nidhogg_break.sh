#!/usr/bin/env bash
# test_nidhogg_break.sh — Níðhöggr's rung-1 steer is submitted and read back, or it says not delivered (P-0160).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/fake" "$T/home" "$T/state"
cat >"$T/fake/herdr" <<'H'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "agent send-keys") printf '%s\n' "$*" >>"$T/calls" ;;
  "agent prompt")
    printf '%s\n' "$*" >>"$T/calls"
    printf '%s\n' "${4:-}" >"$T/box" ;;
  "pane send-keys")
    printf '%s\n' "$*" >>"$T/calls"
    [ "${MODE:-works}" = stuck ] || : >"$T/box" ;;
  "pane read")
    if [ -s "$T/box" ]; then
      printf '────────────────────────────────────\n❯ %s\n────────────────────────────────────\n  ⏵⏵ auto mode on\n' "$(cat "$T/box")"
    else
      printf '────────────────────────────────────\n❯ \n────────────────────────────────────\n  ⏵⏵ auto mode on\n'
    fi ;;
  "agent read") printf 'the agent is working\n' ;;
  *) exit 1 ;;
esac
H
chmod +x "$T/fake/herdr"
export T PATH="$T/fake:$PATH" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" BROKK_STATE_OVERRIDE="$T/state" YMIR_NIDHOGG_WAIT=0
fail=0
ok() { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

: >"$T/calls"; : >"$T/box"
out="$(bash "$ROOT/bin/gates/nidhogg.sh" break w1:p1 --message "stop the loop" 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *steered*) true ;; *) false ;; esac && grep -q 'pane send-keys w1:p1 Enter' "$T/calls" \
  && ok "a steer left in Claude's prompt box is submitted with Enter and read back" \
  || bad "steer not submitted: rc=$rc out=$out calls=$(cat "$T/calls" 2>/dev/null)"

: >"$T/calls"; : >"$T/box"
out="$(MODE=stuck bash "$ROOT/bin/gates/nidhogg.sh" break w1:p1 --message "stop the loop" 2>&1)"; rc=$?
[ "$rc" != 0 ] && case "$out" in *"not delivered"*) true ;; *) false ;; esac \
  && ok "a steer that still stands in the box is filed not delivered" \
  || bad "stuck steer not named: rc=$rc out=$out"
exit "$fail"
