#!/usr/bin/env bash
# test_background_units_yield.sh — the minute failsafe and the update loop's proof run yield and are capped (2026-12-06).
# Renders desk-failsafe from the register against a fake pin, and reads the update loop's own unit text. Nothing installed.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fail=0; ok(){ printf 'ok    %s\n' "$1"; }; bad(){ printf 'FAIL  %s\n' "$1"; fail=1; }
unit="$(cd "$ROOT" && PYTHONDONTWRITEBYTECODE=1 python3 -c "
import sys,yaml; sys.path.insert(0,'bin/engine'); import units
from pathlib import Path
e=[x for x in yaml.safe_load(open('config/units.yaml'))['units'] if x['name']=='desk-failsafe'][0]
print(units.render_entry(e,Path('/pin'),{})['desk-failsafe.service'])")"
for l in Nice=10 CPUWeight=20 CPUQuota=50% IOSchedulingClass=idle SuccessExitStatus=3; do
  printf '%s\n' "$unit" | grep -qx "$l" && ok "desk-failsafe carries $l" || bad "desk-failsafe lacks $l"
done
loop="$(sed -n '/ymir-update-loop.service" <<UNIT/,/^UNIT$/p' "$ROOT/bin/engine/update-loop.sh")"
for l in Nice=15 CPUWeight=10 'CPUQuota=${YMIR_UPDATE_CPU_QUOTA:-200%}' IOSchedulingClass=idle; do
  printf '%s\n' "$loop" | grep -qxF "$l" && ok "update-loop carries $l" || bad "update-loop lacks $l"
done
exit "$fail"
