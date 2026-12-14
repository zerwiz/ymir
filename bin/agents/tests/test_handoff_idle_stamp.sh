#!/usr/bin/env bash
# test_handoff_idle_stamp.sh — a re-seated id never inherits an earlier seat's idle stamp (#1274 judge, item 1).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
pass=0; fail=0
ok(){ printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad(){ printf '  FAIL %s\n' "$1"; fail=$((fail+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
STATE="$T/state"; mkdir -p "$STATE"; SILENT_GRACE=1800; IDLE_DIR="$STATE/.handoff-idle"; mkdir -p "$IDLE_DIR"
eval "$(sed -n '/^idle_age() {/,/^}/p' "$ROOT/bin/agents/eindri-handoff.sh")"
declare -F idle_age >/dev/null || { echo "idle_age not found"; exit 1; }
id="pr-zerwiz--ymir-9999-review"
# an earlier seat of this id left a stamp two hours ago; the new seat's meta is written now
printf '%s\n' "$(( $(date +%s) - 7200 ))" >"$IDLE_DIR/$id"
: >"$STATE/$id.meta"
if idle_age "$id"; then bad "a re-seated id with a stale stamp reads as idle past the grace"; else ok "a re-seated id with a stale stamp starts its grace afresh"; fi
s="$(cat "$IDLE_DIR/$id")"; [ $(( $(date +%s) - s )) -lt 60 ] && ok "the stale stamp is replaced by a fresh one" || bad "the stale stamp stayed"
# the same seat, idle past the grace with its meta older than the stamp, still reads as idle
id2="genuinely-idle"; : >"$STATE/$id2.meta"; touch -d '3 hours ago' "$STATE/$id2.meta"
printf '%s\n' "$(( $(date +%s) - 7200 ))" >"$IDLE_DIR/$id2"
if idle_age "$id2"; then ok "a seat idle past its grace, under its own stamp, still reads idle"; else bad "a real long idle was hidden"; fi
printf 'handoff idle stamp: %d passed, %d failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
