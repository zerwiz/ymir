#!/usr/bin/env bash
# test_units_capabilities.sh — plan 444: a machine capability gates a unit; no hardware, no unit.
# A unit registered with `capabilities: [voice]` is skipped on a seat whose capability list lacks it,
# and an installed copy is turned off; the list comes from the test seam, the machine file and the
# fleet registry row (ear/gpu).
# Usage: test_units_capabilities.sh      Exit: 0 all pass · 1 a failure.
set -u
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
UNITS="$ROOT/bin/engine/units.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"
export YMIR_HOME="$T/ymirhome" YMIR_STATE_DIR="$T/state"
export YMIR_UNIT_DIR="$T/units" YMIR_APPLICATIONS_DIR="$T/apps" YMIR_AUTOSTART_DIR="$T/autostart"
export YMIR_UNITS_NO_SYSTEMCTL=1 YMIR_UNITS_NO_ROLE_PROBE=1 YMIR_UNITS_ROLES=all YMIR_RUNTIME_DIR="$T/pin"
unset YMIR_UNITS_CAPABILITIES YMIR_UNITS_HOST YMIR_FLEET_REGISTRY 2>/dev/null || true
mkdir -p "$HOME" "$YMIR_HOME/hodd/data" "$YMIR_UNIT_DIR" "$YMIR_APPLICATIONS_DIR" "$YMIR_AUTOSTART_DIR" "$T/pin"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }

# 1. the register really declares a capability on a voice/meeting unit
grep -q 'name: snotra-ear.*capabilities: \[voice\]' "$ROOT/config/units.yaml" \
  && t "the register declares snotra-ear needs [voice]" true || t "the register declares snotra-ear needs [voice]" false

# 2. seam: no capability => skipped; capability => owed
out="$(YMIR_UNITS_CAPABILITIES="" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "a seat without the capability skips the unit" grep -q '"snotra-ear","service","skipped","this seat lacks capability voice"' <<<"$out"
out="$(YMIR_UNITS_CAPABILITIES="voice" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "a seat with the capability owes the unit" grep -q '"snotra-ear","service","absent"' <<<"$out"

# 3. an installed copy on a seat that lacks the capability is turned off (file kept, no systemctl)
printf '[Service]\nExecStart=%s/bin/true\n' "$T/pin" >"$YMIR_UNIT_DIR/snotra-ear.service"
out="$(YMIR_UNITS_CAPABILITIES="" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "an installed copy is turned off where the capability is absent" grep -q '"snotra-ear","service","not-seated"' <<<"$out"
t "the check names the missing capability" bash -c 'YMIR_UNITS_CAPABILITIES="" bash "$0" check 2>&1 | grep -q "CAPABILITY.*lacks capability voice"' "$UNITS"
rm -f "$YMIR_UNIT_DIR/snotra-ear.service"

# 4. fleet registry: an ear seat has voice, a seat without gpu/ear does not
cat >"$T/fleet.json" <<'J'
{"ear": ["earbox"], "hosts": {
  "earbox": {"roles": ["dev"]},
  "plainbox": {"roles": ["dev"]},
  "gpuless": {"roles": ["dev"], "gpu": [{"name": "x"}]}
}}
J
out="$(YMIR_UNITS_HOST=earbox YMIR_FLEET_REGISTRY="$T/fleet.json" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "a seat named in the ear list has the voice capability" grep -q '"snotra-ear","service","absent"' <<<"$out"
out="$(YMIR_UNITS_HOST=plainbox YMIR_FLEET_REGISTRY="$T/fleet.json" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "a seat with no ear and no gpu lacks the capability" grep -q '"this seat lacks capability voice"' <<<"$out"
out="$(YMIR_UNITS_HOST=gpuless YMIR_FLEET_REGISTRY="$T/fleet.json" bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "a seat with a gpu has the voice capability" grep -q '"snotra-ear","service","absent"' <<<"$out"

# 5. the machine's own file can declare the capability
mkdir -p "$YMIR_HOME/config/machines/filebox"
printf 'capabilities:\n  - voice\n' >"$YMIR_HOME/config/machines/filebox/capabilities.yaml"
out="$(YMIR_UNITS_HOST=filebox bash "$UNITS" write snotra-ear --dry-run 2>&1)"
t "config/machines/<host>/capabilities.yaml is read" grep -q '"snotra-ear","service","absent"' <<<"$out"

printf 'test_units_capabilities: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
