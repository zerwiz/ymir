#!/usr/bin/env bash
# A seat that serves no speech skips the voice checks; it does not fail them (P-0117).
# A seat that SERVES speech but has no idle-stop is also a clean skip (P-0199): no install ships
# ~/.local/bin/kokoro-idle-stop.sh, so that check fails the install's own test, not the machine.
set -u
ROOT_REPO="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SMOKE="$ROOT_REPO/systems/skirnir/services/smoke.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

run_body() {  # <body> <extra setup>
  HOME="$T" timeout 60 bash -c '
    PASS=0; SKIP=0; FAIL=0
    ok() { PASS=$((PASS+1)); }; skip() { SKIP=$((SKIP+1)); }; bad() { FAIL=$((FAIL+1)); echo "bad: $1" >&2; }
    speaks() { return 1; }; curl() { return 7; }; sleep() { :; }
    kokoro_port_squatter() { :; }
    eval "$2"
    ROOT="$HOME"; SCRIPT_DIR="$HOME"; NOTES="$HOME"; H="$HOME"; KBASE=http://127.0.0.1:9; KPORT=9
    eval "$1"
    printf "%s %s" "$FAIL" "$SKIP"
  ' _ "$1" "$2" 2>"$T/err"
}

fail=0
body="$(
  sed -n '/^# ── 3 /,/^# ── 4 /p' "$SMOKE"
  sed -n '/^# ── 11 /,/^\[ -d "\$H\/state\/saves\/assistant"/p' "$SMOKE"
  sed -n '/^# ── F /,/^# ── H /p' "$SMOKE"
)"
got="$(run_body "$body" 'systemctl() { return 1; }')"
case "$got" in
  "0 "[1-9]*) printf 'ok - a seat with no speech skips the voice checks (%s)\n' "$got" ;;
  *) printf 'not ok - fail/skip = %s\n' "$got"; cat "$T/err"; fail=1 ;;
esac

body2="$(
  sed -n '/^# ── 11 /,/^\[ -d "\$H\/state\/saves\/assistant"/p' "$SMOKE"
  sed -n '/^# ── G /,/^# ── H /p' "$SMOKE"
)"
got2="$(run_body "$body2" 'SPEECH=1; systemctl() { return 0; }; bash() { return 0; }')"
case "$got2" in
  "0 "[1-9]*) printf 'ok - a speech seat with no shipped idle-stop skips the check (%s)\n' "$got2" ;;
  *) printf 'not ok - speech seat fail/skip = %s\n' "$got2"; cat "$T/err"; fail=1 ;;
esac
exit "$fail"
