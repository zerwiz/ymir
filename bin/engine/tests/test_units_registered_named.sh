#!/usr/bin/env bash
# test_units_registered_named.sh — the units that were installed but on no register row (plan 435; P-0151)
# stay registered. `units.sh check` reports an installed unit that names a Ymir tree and is not in
# config/units.yaml; a writer cannot register a unit, so the row is the mend.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
REG="$ROOT/config/units.yaml"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
for n in gimle-oidc whiteboard-proof ymir-update-loop rodd-toolbox rodd-voice; do
  if grep -qE "^[[:space:]]*-[[:space:]]*\\{[[:space:]]*name:[[:space:]]*$n([,[:space:]]|\\})" "$REG"; then
    ok "$n is in the register"
  else
    bad "$n is not in config/units.yaml"
  fi
done
[ "$fail" = 0 ] && echo "test_units_registered_named: PASS" || echo "test_units_registered_named: FAIL"
exit "$fail"
