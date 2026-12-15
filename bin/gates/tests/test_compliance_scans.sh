#!/usr/bin/env bash
# test_compliance_scans.sh — the one-pass Rule 07 config scan and skill-index scan still find faults (plan 448).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CFG="$ROOT/.agents/skills/galdr-ymirsystem/scripts/config-scan.py"
SKILL="$ROOT/.agents/skills/galdr-ymirsystem/scripts/skill-index-scan.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }
g() { git -C "$1" -c user.name=t -c user.email=t@example.invalid "${@:2}" >/dev/null 2>&1; }

R="$T/repo"; mkdir -p "$R/config" "$R/tests"
printf 'model: "opencode-go/some-model"\n' > "$R/config/bad.yaml"
printf 'path: /home/someone/notes.md\n' > "$R/config/path.yaml"
printf 'value: clean\n' > "$R/config/good.yaml"
printf 'model: opencode-go/only-in-a-test\n' > "$R/tests/fixture.yaml"
g "$R" init -q -b main; g "$R" add -A; g "$R" commit -qm fixture
out="$(python3 "$CFG" "$R")"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '^bad' \
  && printf '%s' "$out" | grep -q 'config/bad.yaml(model)' \
  && printf '%s' "$out" | grep -q 'config/path.yaml(path)' \
  && ! printf '%s' "$out" | grep -q 'good.yaml' \
  && ok "the config scan names a model value and an absolute user path, and skips tests for the model class" \
  || bad "config scan finding" "rc=$rc $out"
printf 'value: clean\n' > "$R/config/bad.yaml"; printf 'value: clean\n' > "$R/config/path.yaml"
g "$R" add -A; g "$R" commit -qm clean
out="$(python3 "$CFG" "$R")"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '^clean' && ok "a clean config is clean" || bad "config clean" "rc=$rc $out"

S="$T/skills"
mkdir -p "$S/.agents/skills/alpha" "$S/.agents/skills/galdr-ymirsystem/assets" "$S/.agents/agents"
: > "$S/.agents/skills/alpha/SKILL.md"
printf '  "alpha","docs","ok"\n' > "$S/.agents/skills/README.md"
printf 'see .agents/skills/alpha and .agents/skills/ghost\n' > "$S/.agents/skills/galdr-ymirsystem/assets/a.md"
: > "$S/.agents/agents/brokk.md"
out="$(python3 "$SKILL" "$S")"
case "$out" in *".agents/skills/ghost"*) ok "the skill-index scan names a dead cited skill" ;;
  *) bad "skill scan dead path" "$out" ;; esac
printf 'see .agents/skills/alpha\n' > "$S/.agents/skills/galdr-ymirsystem/assets/a.md"
out="$(python3 "$SKILL" "$S")"
case "$out" in 1$'\t'$'\t'$'\t'*) ok "a clean skill index and citations pass" ;;
  *) bad "skill scan clean" "$out" ;; esac

[ "$fail" = 0 ] && printf 'PASS test_compliance_scans\n' || printf 'FAIL test_compliance_scans\n'
exit "$fail"
