#!/usr/bin/env bash
# test_home_state_doors.sh — vor-crew-state.sh and erindi-brief.sh read the errand's record from the
# home's state dir, not from the code tree they run in; BROKK_STATE_OVERRIDE still wins.
# DOORS_ROOT=<tree> judges another tree's doors (the control run against main).
set -u
ROOT="${DOORS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (got: $2)" ;; esac; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/home/state" "$TMP/code/state" "$TMP/over" "$TMP/wt" "$TMP/data" "$TMP/data2" "$TMP/config"

record() {  # <state-dir> <status-line>
  printf 'kind=ship\nmode=local-only\nproject=somerepo\nworktree=%s\nbackend=none\n' "$TMP/wt" > "$1/t1.meta"
  printf '%s\n' "$2" > "$1/t1.status"
}
door() {  # <script> [args] — a clean seat: a home, a separate code tree, no inherited override
  env -u YMIR_STATE_DIR -u YMIR_HOARD -u BROKK_ROOT_OVERRIDE -u BROKK_STATE_OVERRIDE -u BROKK_DATA_OVERRIDE \
    YMIR_HOME="$TMP/home" YMIR_CONFIG_DIR="$TMP/config" BROKK_HOME="$TMP/code" ${EXTRA:-} \
    bash "$ROOT/$1" "${@:2}" 2>&1
}

record "$TMP/home/state" "done: from-the-home"

has "vor-crew-state reads the home's record" "$(door bin/records/vor-crew-state.sh t1)" "from-the-home"

out="$(EXTRA="BROKK_DATA_OVERRIDE=$TMP/data" door bin/agents/erindi-brief.sh t1 --relaunch)"
has "erindi-brief --relaunch finds the home's record with only BROKK_DATA_OVERRIDE" "$out" "scaffolded:"
brief="$(cat "$TMP/data/t1/brief.md" 2>/dev/null)"
has "its status file is on the home's shelf" "$brief" "'$TMP/home/state/t1.status'"

record "$TMP/over" "done: from-the-override"
has "BROKK_STATE_OVERRIDE wins in vor-crew-state" \
  "$(EXTRA="BROKK_STATE_OVERRIDE=$TMP/over" door bin/records/vor-crew-state.sh t1)" "from-the-override"
EXTRA="BROKK_DATA_OVERRIDE=$TMP/data2 BROKK_STATE_OVERRIDE=$TMP/over" door bin/agents/erindi-brief.sh t1 --relaunch >/dev/null
has "BROKK_STATE_OVERRIDE wins in erindi-brief" "$(cat "$TMP/data2/t1/brief.md" 2>/dev/null)" "'$TMP/over/t1.status'"

if [ "$fail" = 0 ]; then echo "test_home_state_doors.sh: all passed"; else echo "test_home_state_doors.sh: FAILED" >&2; fi
exit "$fail"
