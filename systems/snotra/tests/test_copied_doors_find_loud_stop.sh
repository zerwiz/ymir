#!/usr/bin/env bash
# test_copied_doors_find_loud_stop.sh — the ear's doors still start when fleet-ensure.sh copies them into ~/.fleet.
# Plan 389 made each door source bin/gates/loud-stop.sh by walking up from its own path; a copy in ~/.fleet walked
# up to / and every start died with "//bin/gates/loud-stop.sh: No such file or directory" (2026-12-14).
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; ROOT="$(cd "$HERE/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
for d in snotra-capture snotra-detect snotra-live; do
  mkdir -p "$T/fleet"; cp "$ROOT/systems/snotra/services/ear/$d.sh" "$T/fleet/$d.sh"
  # Only the head of the door runs: the lines up to the loud-stop source, then a marker.
  head_n="$(grep -n '^unset _loud$' "$T/fleet/$d.sh" | cut -d: -f1)"
  [ -n "$head_n" ] || { no "$d: the loud-stop lookup is in place"; continue; }
  { head -n "$head_n" "$T/fleet/$d.sh"; echo 'echo HEAD-PASSED'; } > "$T/fleet/$d.head.sh"
  out="$(HOME="$T/home" SNOTRA_DOORS_DIR="$ROOT/bin" bash "$T/fleet/$d.head.sh" run 2>&1)"
  { grep -q HEAD-PASSED <<<"$out" && ! grep -q 'No such file' <<<"$out"; } && ok "$d: a copy in ~/.fleet finds loud-stop through SNOTRA_DOORS_DIR" || no "$d: copy ($out)"
  out="$(HOME="$T/home" SNOTRA_DOORS_DIR= YMIR_ROOT_DIR="$ROOT" bash "$T/fleet/$d.head.sh" run 2>&1)"
  { grep -q HEAD-PASSED <<<"$out" && ! grep -q 'No such file' <<<"$out"; } && ok "$d: a copy finds it through YMIR_ROOT_DIR" || no "$d: root ($out)"
  # P-0195: the unit names no env at all; the fallback is the pin under the operator's home.
  mkdir -p "$T/home/ymir-runtime/bin/gates"
  cp "$ROOT/bin/gates/loud-stop.sh" "$T/home/ymir-runtime/bin/gates/loud-stop.sh"
  out="$(HOME="$T/home" SNOTRA_DOORS_DIR= YMIR_ROOT_DIR= bash "$T/fleet/$d.head.sh" run 2>&1)"
  { grep -q HEAD-PASSED <<<"$out" && ! grep -q 'No such file' <<<"$out"; } && ok "$d: a copy with no env finds it through ~/ymir-runtime" || no "$d: pin ($out)"
  out="$(bash "$ROOT/systems/snotra/services/ear/$d.sh" --help 2>&1 | head -1)"
  [ -n "$out" ] && ok "$d: the door in the tree still answers --help" || no "$d: --help"
done
exit $fail
