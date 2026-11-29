#!/usr/bin/env bash
# test_seat_check_writes_nothing.sh — `seat-surface.sh --check` reads the seat files and writes none (plan 389).
# Every case runs under a throwaway HOME and home; the real seat is never touched.
set -u
ROOT="$(CDPATH='' command cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.pi/agent" "$T/ymirhome/hodd/identity"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
printf 'seats:\n  probehost:\n    primary: Probe\n' > "$T/ymirhome/hodd/identity/seats.yaml"
check() { HOME="$T/home" YMIR_HOME="$T/ymirhome" YMIR_HOST=probehost bash "$ROOT/bin/seat/seat-surface.sh" --check 2>&1; }
snapshot() { find "$T/home" | sort; find "$T/home" -type f -exec cksum {} + | sort; }

before="$(snapshot)"; out="$(check)"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$out" | grep -q 'is not rendered' && ok "an unrendered seat fails the check, by name" || bad "rc=$rc: $out"
[ "$(snapshot)" = "$before" ] && ok "the check created nothing" || bad "the check wrote files into HOME"

printf 'sentinel\n' > "$T/home/.pi/agent/AGENTS.seat.md"
printf 'sentinel\n' > "$T/home/.pi/agent/CLAUDE.seat.md"
before="$(snapshot)"; out="$(check)"; rc=$?
[ "$rc" != 0 ] && ok "a stale seat file fails the check" || bad "a stale seat file passed: $out"
[ "$(snapshot)" = "$before" ] && ok "the check changed no file" || bad "the check rewrote a seat file"
exit "$fail"
