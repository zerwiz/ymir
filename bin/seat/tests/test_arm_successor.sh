#!/usr/bin/env bash
# test_arm_successor.sh — a successor arm client that cannot take the helm exits non-zero at once.
#
# The Pi extension spawns the next client with BROKK_WATCH_PREDECESSOR_ARM_PID set and gives an unready
# one 1000 ms to exit. A successor that cannot attach is a failed successor, never an idle one.
#   1. successor, helm refused (no pin)            → exit 3 inside a second, one FAILED line
#   2. successor, --attach-only, session not owner → exit 3 inside a second
#   3. ordinary arm (no predecessor), same cases   → exit 0, unchanged
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
ARM="$ROOT/bin/pi/syn-watch-arm.sh"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/xdg" YMIR_HOME="$T/ymirhome"
unset YMIR_RUNTIME_DIR YMIR_ARM_TREE YMIR_ARM_PINNED BROKK_WATCH_PREDECESSOR_ARM_PID 2>/dev/null || true
mkdir -p "$HOME" "$YMIR_HOME/config" "$T/state"
export BROKK_STATE_OVERRIDE="$T/state" BROKK_MACHINE_STATE_DIR="$T/machine" BROKK_HOME="$T/ymirhome"
unset BROKK_SESSION_PID BROKK_ROOT_OVERRIDE

timed() {  # <seconds-var> <rc-var> <out-var> -- cmd…
  local t0 t1; t0=$(date +%s%N)
  _out="$(timeout 5 "${@}" 2>&1)"; _rc=$?
  t1=$(date +%s%N); _ms=$(( (t1 - t0) / 1000000 ))
}

# 1 — helm refused (no pin configured)
BROKK_WATCH_PREDECESSOR_ARM_PID=4242 timed bash "$ARM" --restart
t "successor, no pin: exits 3" [ "$_rc" -eq 3 ]
t "successor, no pin: exits within a second" [ "$_ms" -lt 1000 ]
t "successor, no pin: says why on a FAILED line" grep -q 'watcher: FAILED - successor cannot attach' <<<"$_out"
printf '    before/after, successor: rc=%s ms=%s\n    %s\n' "$_rc" "$_ms" "$(grep -m1 FAILED <<<"$_out")"

# 2 — attach-only, and this session does not hold the helm
export YMIR_ARM_TREE=1
BROKK_WATCH_PREDECESSOR_ARM_PID=4242 timed bash "$ARM" --restart --attach-only
t "successor, attach-only, not the owner: exits 3" [ "$_rc" -eq 3 ]
t "successor, attach-only: exits within a second" [ "$_ms" -lt 1000 ]
t "successor, attach-only: names the helm" grep -q 'does not hold the helm' <<<"$_out"

# 3 — the ordinary arm keeps its behaviour
timed bash "$ARM" --restart --attach-only
t "ordinary arm, attach-only, not the owner: exit 0" [ "$_rc" -eq 0 ]
t "ordinary arm: no FAILED line" bash -c '! grep -q "successor cannot attach" <<<"$1"' _ "$_out"
unset YMIR_ARM_TREE
timed bash "$ARM" --restart
t "ordinary arm, no pin: exit 0 (read-only)" [ "$_rc" -eq 0 ]

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
