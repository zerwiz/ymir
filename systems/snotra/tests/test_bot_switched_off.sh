#!/usr/bin/env bash
# test_bot_switched_off.sh — the meeting bot stands down when Meetings is off at the desk, and names a real
# fault when it is on but its engine is stopped (2026-12-06). Fenced: a fake docker that reports the engine
# stopped, an empty home, a temp switch dir; no key, no network.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0; ok(){ printf 'ok    %s\n' "$1"; }; bad(){ printf 'FAIL  %s\n' "$1"; fail=1; }
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/sw"
printf '#!/bin/sh\ncase "$1" in inspect) case "$*" in *State.Running*) echo false;; esac; exit 0;; exec) exit 1;; esac\n' >"$TMP/bin/docker"
chmod +x "$TMP/bin/docker"
bot(){ env -u VEXA_API_KEY -u VEXA_API_URL -u VEXA_API_URLS PATH="$TMP/bin:$PATH" YMIR_HOME="$TMP/home" \
  SNOTRA_CONF=/dev/null GIMLE_SWITCH_DIR="$TMP/sw" bash "$ROOT/systems/snotra/services/ear/snotra-bot.sh" status 2>&1; }

out="$(bot)"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$out" | grep -q 'stopped but not switched off' && ok "on and stopped: a named fault, not line 81" || bad "on: rc=$rc $out"
touch "$TMP/sw/meetings"
out="$(bot)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'switched off at the desk' && ok "switched off: the bot stands down quietly" || bad "off: rc=$rc $out"
exit "$fail"
