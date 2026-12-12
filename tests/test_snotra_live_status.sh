#!/usr/bin/env bash
# test_snotra_live_status.sh — a status read of the live tail never kills the door.
# No pid file means "not running"; a state file that cannot be read is still a failure.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOOR="$ROOT/systems/snotra/services/ear/snotra-live.sh"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
bad(){ FAIL=$((FAIL+1)); printf 'FAIL %s — %s\n' "$1" "${2-}"; }
TMP=$(mktemp -d); trap 'kill ${SLEEPER:-} 2>/dev/null; rm -rf "$TMP"' EXIT
export HOME="$TMP" YMIR_HOME="$TMP/home" YMIR_LOUD_STOP_NOTIFY=0
WORK="$YMIR_HOME/state/snotra-live"
run(){ o="$(bash "$DOOR" "$@" 2>&1)"; rc=$?; }
want(){ # name rc pattern
  if [ "$rc" = "$2" ] && grep -q -- "$3" <<<"$o" && ! grep -q 'stopped at line' <<<"$o"; then ok "$1"; else bad "$1" "rc=$rc $o"; fi; }

run status; want "status with no pid file says stopped, exit 0" 0 'state:stopped'
run stop;   want "stop with nothing running says so" 1 'no live tail is running'
run tail;   want "tail with nothing running says so" 1 'no live tail is running'

sleep 30 & SLEEPER=$!
echo "$SLEEPER" > "$WORK/ffmpeg.pid"
run status; want "listening with no other state file yet" 0 'worker:none,slices_done:0'
echo "$TMP/doc.md" > "$WORK/docpath"; echo "# header only" > "$TMP/doc.md"
run status; want "listening with no line heard yet" 0 'state:listening'
echo "[00:00:00] hello" >> "$TMP/doc.md"
run status; want "listening shows the last line" 0 'hello'

# a real failure stays a failure: the pid file is there and cannot be read
rm -f "$WORK/ffmpeg.pid"; mkdir "$WORK/ffmpeg.pid"
run status
if [ "$rc" != 0 ] && ! grep -q 'state:stopped' <<<"$o"; then ok "an unreadable pid file still fails"; else bad "an unreadable pid file still fails" "rc=$rc $o"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
