#!/usr/bin/env bash
# test_mode.sh — a way of working installs into any home, filled from that home's own facts, and never
# overwrites what its user changed (plan 347). Fixture home; every name is invented (RULES/04).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/agents/mode.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
H="$T/home"; mkdir -p "$H/hodd/identity" "$H/hodd/data" "$H/config"
printf 'allfather:\n  name: Ada\n  display: Operator Ada\n' >"$H/hodd/identity/operator.yaml"
printf '{"heart": "heart-box", "hosts": {}}\n' >"$H/hodd/data/fleet.json"
printf 'auto: off\n' >"$H/config/arm.yaml"   # the user's own file, already there
export YMIR_HOME="$H"

t "the shelf lists the first two modes"            bash -c 'o="$(bash "$1" list)"; grep -q "^sweep" <<<"$o" && grep -q "^arm-holder" <<<"$o"' _ "$DOOR"
t "show prints what the mode is for"               bash -c 'bash "$1" show sweep | grep -qi "pull request"' _ "$DOOR"
t "every shipped mode passes its check"            bash "$DOOR" check
t "a mode installs into the home"                  bash "$DOOR" install sweep
t "the runbook lands, filled from the home"        grep -q 'Operator Ada' "$H/hodd/docs/runbooks/sweep.md"
t "no placeholder is left in it"                   bash -c '! grep -qE "\{(operator|heart)\}" "$1"' _ "$H/hodd/docs/runbooks/sweep.md"
t "the heart is named from the fleet registry"     grep -q 'heart-box' "$H/hodd/docs/runbooks/sweep.md"
bash "$DOOR" install arm-holder >"$T/out" 2>&1
t "an existing config is left as the user wrote it" grep -qx 'auto: off' "$H/config/arm.yaml"
t "and the door says it kept it"                   grep -q 'kept' "$T/out"
t "an installed mode passes its check"             bash "$DOOR" check arm-holder

printf '\nmy own line\n' >>"$H/hodd/docs/runbooks/sweep.md"
bash "$DOOR" update sweep >"$T/out" 2>&1
t "update keeps a runbook the user edited"         grep -q 'my own line' "$H/hodd/docs/runbooks/sweep.md"
t "and says so"                                    grep -q 'edited' "$T/out"

# a shipped change reaches an untouched copy
S="$T/shelf"; cp -r "$ROOT/.agents/modes" "$S"; export YMIR_MODES_DIR="$S"
H2="$T/home2"; cp -r "$H" "$H2"; rm -rf "$H2/hodd/docs" "$H2/config/modes.json"
YMIR_HOME="$H2" bash "$DOOR" install sweep >/dev/null 2>&1
printf '\nshipped change\n' >>"$S/sweep/runbook.md"
YMIR_HOME="$H2" bash "$DOOR" update >/dev/null 2>&1
t "update renews an untouched copy"                grep -q 'shipped change' "$H2/hodd/docs/runbooks/sweep.md"
printf -- '---\nname: broken\n---\n' >"$T/x"; mkdir -p "$S/broken"; cp "$T/x" "$S/broken/MODE.md"
t "a mode with no description or runbook fails check" bash -c '! bash "$1" check broken' _ "$DOOR"
unset YMIR_MODES_DIR
printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
