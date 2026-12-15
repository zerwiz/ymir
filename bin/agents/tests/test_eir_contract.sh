#!/usr/bin/env bash
# test_eir_contract.sh — plan 444: an owed surface has a route (a mend, a decision or a declared-off),
# a package need never runs in the safe mend, and a surface owed >24h opens its own decision.
# Usage: test_eir_contract.sh      Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT="$(cd "$HERE/../../.." && pwd)"
EIR="$HERE/../eir-doctor.sh"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_EIR_TEST=1 YMIR_EIR_ROLES="" YMIR_EIR_MACHINE="testseat"
mkdir -p "$T/bin" "$T/home/config/machines/testseat"
cat >"$T/bin/npm" <<S
#!/usr/bin/env bash
if [ "\${1-}" = prefix ]; then echo "$T/npm"; exit 0; fi
if [ "\${1-}" = i ] || [ "\${1-}" = install ]; then
  pkg="\${@: -1}"; printf '#!/bin/sh\\nexit 0\\n' >"$T/bin/\${pkg##*/}"; chmod +x "$T/bin/\${pkg##*/}"; exit 0
fi
exit 1
S
chmod +x "$T/bin/npm"
export PATH="$T/bin:$PATH"

cat >"$T/surfaces.yaml" <<'Y'
version: 1
surfaces:
  - { name: tneed,   risk: safe, roles: all, why: "needs a package", needs: "npm:fake-design-mcp" }
  - { name: task,    risk: ask,  roles: all, why: "needs a decision" }
  - { name: toff,    risk: never, roles: all, why: "report only" }
  - { name: tgood,   risk: safe, roles: all, why: "always healthy" }
Y
cat >"$T/fake.sh" <<F
s_tneed() { [ -f "$T/tneed.ok" ]; }
f_tneed() { touch "$T/tneed.ok"; }
s_task()  { [ -f "$T/task.ok" ]; }
f_task()  { touch "$T/task.ok"; }
s_toff()  { return 1; }
s_tgood() { return 0; }
F
run() { env EIR_NOW="${EIR_NOW:-}" YMIR_HOME="$T/home" BROKK_STATE_OVERRIDE="$T/home/state" \
        YMIR_EIR_REGISTER="$T/surfaces.yaml" YMIR_EIR_TEST_SURFACES="$T/fake.sh" bash "$EIR" "$@" 2>&1; }

# 0. the housewatch door exists (P-0046): a surface row, a check, a mend, and a register unit
t "housewatch has a register row and an Eir check+mend" bash -c 'grep -q "name: housewatch" "$1/surfaces.yaml" && grep -q "^s_housewatch()" "$2" && grep -q "^f_housewatch()" "$2"' _ "$ROOT/.agents/config" "$EIR"
t "housewatch is rendered by the unit register with a 5-minute timer" bash -c 'grep -A10 "name: housewatch" "$1/config/units.yaml" | grep -q "every: 5min"' _ "$ROOT/.agents"

# 1. a package need is never installed by the safe mend; the installer command is named
out="$(run fix --safe)"
t "a safe surface with an unmet package need is not mended" [ ! -f "$T/tneed.ok" ]
t "the owe line names the need and the installer door" grep -q '^eir: owed tneed (needs npm:fake-design-mcp) — npm i -g fake-design-mcp$' <<<"$out"
# asked by name, the installer door runs and the surface mends
out="$(run fix tneed)"
t "a named mend runs the installer door and then mends" bash -c '[ -f "$1/tneed.ok" ] && grep -q "^eir: mended tneed$" <<<"$0"' "$out" "$T"

# 2. check --contract fails an owed surface with no route
rm -f "$T/tneed.ok" "$T/bin/fake-design-mcp"
out="$(run check --contract)"; rc=$?
t "contract: an unowned owed surface fails (exit 1)" [ "$rc" -eq 1 ]
t "contract: the surface is named with why and action" grep -q '"tneed","safe",.*"npm i -g fake-design-mcp"' <<<"$out"
t "contract: the ask surface is unowned until decided or declared off" grep -q '"task","ask"' <<<"$out"
t "contract: --contract is accepted on check" bash -c '! grep -q "unknown flag" <<<"$0"' "$out"

# 3. declared_off for this machine is a route
cat >"$T/home/config/machines/testseat/surfaces.yaml" <<'Y'
declared_off:
  - surface: tneed
    why: "this seat does not install the package"
  - task
  - toff
Y
rm -f "$T/tneed.ok" "$T/bin/fake-design-mcp"
out="$(run check --contract)"; rc=$?
t "declared_off: an owed surface declared off for this machine passes (contract ok)" bash -c 'grep -q "^contract: ok" <<<"$0" && ! grep -q "contract_unowned" <<<"$0"' "$out"

# 4. a decision row naming the surface is a route
rm -f "$T/home/config/machines/testseat/surfaces.yaml"
printf '#!/bin/sh\nexit 0\n' >"$T/no-notify.sh"; chmod +x "$T/no-notify.sh"
DECISION_STATE="$T/home/state" YMIR_STATE_DIR="$T/home/state" DECISION_HOME="$T/home" YMIR_HOME="$T/home" \
  DECISION_NOTIFY_DOOR="$T/no-notify.sh" \
  bash "$HERE/../decision.sh" ask "What should happen to tneed on this seat?" \
  --recommend "Install fake-design-mcp" --why "test" --kind product --change-if "the operator says no" >/dev/null 2>&1 || true
out="$(run check --contract)"; rc=$?
t "a decision naming the surface gives it a route" bash -c '! awk "/^contract_unowned/{f=1;next} /^contract:/{f=0} f" <<<"$0" | grep -q "\"tneed\""' "$out"

# 5. owed more than 24h with no decision: Eir opens one with the recommendation filled in
rm -rf "$T/home/state" "$T/home/config/machines/testseat/surfaces.yaml"
out="$(EIR_NOW=2026-01-01T00:00:00Z run check --contract)"; rc=$?
t "contract: young debt fails with no decision" [ "$rc" -eq 1 ]
out="$(EIR_NOW=2026-01-02T01:00:00Z run check --contract)"; rc=$?
t "contract: debt older than 24h opens a decision and passes" bash -c 'grep -q "^contract\[1\]{owed,unowned,opened}:" <<<"$0" && grep -qE "^  \"[0-9]+\",\"0\",\"[1-9][0-9]*\"$" <<<"$0"' "$out"
f="$(ls "$T/home/state"/D-*.decision 2>/dev/null | head -1)"
t "the opened decision carries a recommendation and the surface" bash -c '[ -n "$1" ] && grep -q "tneed" "$1" && grep -q "recommend" "$1"' _ "$f"
n1="$(ls "$T/home/state"/D-*.decision 2>/dev/null | wc -l | tr -d ' ')"
out="$(EIR_NOW=2026-01-03T01:00:00Z run check --contract)"; rc=$?
n2="$(ls "$T/home/state"/D-*.decision 2>/dev/null | wc -l | tr -d ' ')"
t "a second run joins the same decision, opens no second one" bash -c '[ "$1" = "$2" ] && grep -q "\"0\"$" <<<"$3"' _ "$n1" "$n2" "$out"
t "the auto-opened decision has the recommendation filled in" grep -q 'fake-design-mcp' "$f"

printf 'test_eir_contract: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
