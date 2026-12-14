#!/usr/bin/env bash
# A seat that serves no speech skips the voice checks; it does not fail them (P-0117).
# The voice sections are lifted from the door and run against stand-ins: no unit, nothing answering.
set -u
ROOT_REPO="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SMOKE="$ROOT_REPO/systems/skirnir/services/smoke.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
body="$(
  sed -n '/^# ── 3 /,/^# ── 4 /p' "$SMOKE"
  sed -n '/^# ── 11 /,/^else bad "idle-stop"/p' "$SMOKE"
  sed -n '/^# ── F /,/^# ── H /p' "$SMOKE"
)"
got="$(HOME="$T" timeout 60 bash -c '
  PASS=0; SKIP=0; FAIL=0
  ok() { PASS=$((PASS+1)); }; skip() { SKIP=$((SKIP+1)); }; bad() { FAIL=$((FAIL+1)); echo "bad: $1" >&2; }
  speaks() { return 1; }; systemctl() { return 1; }; curl() { return 7; }; sleep() { :; }
  kokoro_port_squatter() { :; }
  ROOT="$HOME"; SCRIPT_DIR="$HOME"; NOTES="$HOME"; KBASE=http://127.0.0.1:9; KPORT=9
  eval "$1"
  printf "%s %s" "$FAIL" "$SKIP"
' _ "$body" 2>"$T/err")"
case "$got" in
  "0 "[1-9]*) printf 'ok - a seat with no speech skips the voice checks (%s)\n' "$got"; exit 0 ;;
esac
printf 'not ok - fail/skip = %s\n' "$got"; cat "$T/err"; exit 1
