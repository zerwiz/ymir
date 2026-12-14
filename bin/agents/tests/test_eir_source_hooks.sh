#!/usr/bin/env bash
# test_eir_source_hooks.sh — Eir sees the SOURCE clone's hooks, not only the pin's (P-0137 on a seat: ~/ymir had no
# core.hooksPath, so no commit there met a gate, while the row stayed green on the pin). Usage: no arguments.
set -u
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
EIR="$ROOT/bin/agents/eir-doctor.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf '  ok   %s\n' "$1"; }; bad() { printf '  FAIL %s %s\n' "$1" "${2:-}"; fail=1; }
fn() { awk -v n="$1" 'index($0, n "()") == 1 { p=1 } p { print } p && /(^}|; }$)/ { exit }' "$EIR"; }
git init -q "$T/src"; mkdir "$T/src/.githooks"; printf '#!/bin/sh\n' >"$T/src/.githooks/pre-push"
run() { YMIR_REPO="$1" bash -c 'ROOT="$1"; eval "$2"; eval "$3"; eval "$4"; $5' _ "$T/pin" "$(fn _source_unhooked)" "$(fn _source_clone)" "$(fn _source_seat)" "$2" >/dev/null 2>&1; }
run "$T/src" _source_unhooked && ok "a source clone with no hooks seated is seen" || bad "unseated clone not seen"
run "$T/src" _source_seat && [ "$(git -C "$T/src" config --get core.hooksPath)" = .githooks ] && ok "the mend seats core.hooksPath" || bad "not mended"
run "$T/src" _source_unhooked && bad "a seated clone still reads unhooked" || ok "a seated clone reads green"
git -C "$T/src" config core.hooksPath /elsewhere; run "$T/src" _source_seat; [ "$(git -C "$T/src" config --get core.hooksPath)" = /elsewhere ] && ok "a hooks path chosen on purpose is left" || bad "overwrote a chosen path"
run "$T/none" _source_unhooked && bad "a seat with no source clone went red" || ok "no source clone owes nothing"
grep -q '_source_unhooked' <<<"$(fn s_gates)" && grep -q '_source_seat' <<<"$(fn f_gates)" && ok "the gates row asks and mends" || bad "the gates row does not ask"
[ "$fail" = 0 ] && echo "test_eir_source_hooks: PASS" || echo "test_eir_source_hooks: FAIL"
exit "$fail"
