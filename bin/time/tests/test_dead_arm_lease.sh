#!/usr/bin/env bash
# test_dead_arm_lease.sh — a lease that names a dead pid is NOT a held arm.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
pass=0; fail=0
ok(){ printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad(){ printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_STATE_DIR="$T/state"; mkdir -p "$YMIR_STATE_DIR"
# a lease that names a pid which cannot be alive
( exit 0 ) & dead=$!; wait "$dead" 2>/dev/null
printf 'pid=%s mode=systemd role=counsellor session=%s seat=forseti heartbeat=%s state=%s\n' \
  "$dead" "$dead" "$(date +%s)" "$YMIR_STATE_DIR" >"$YMIR_STATE_DIR/.arm.lease"
out="$(timeout 60 bash "$ROOT/bin/time/saga-session-start.sh" 2>&1 | grep -aE '^arm:|^the lease')"
case "$out" in *"DEAD"*) ok "the head says the lease names a dead process" ;; *) bad "the head says the lease names a dead process" "$out" ;; esac
case "$out" in *"held by"*) bad "it no longer claims a dead lease is held" "$out" ;; *) ok "it no longer claims a dead lease is held" ;; esac
printf 'dead-arm-lease: %d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
