#!/usr/bin/env bash
# skill-find-words.test.sh — the finder answers an agent's own words (plan 416, 2026-12-12).
#
# Measured: the whole query was one literal phrase, so "batch pr", "gather branches", "merge many prs",
# "delete old branches" and "wake queue" found nothing although the doors existed. Each must now return
# the right door FIRST, words in any order, and a query nothing carries names the three closest.
#
# Runs in a throwaway HOME and home shelf; the doors are this tree's own cards.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/h" XDG_DATA_HOME="$TMP/h/.local/share" YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state"
unset YMIR_SKILL_STORE YMIR_BOX_SKILLS YMIR_CARDS_ROOT
mkdir -p "$HOME" "$YMIR_HOME/.agents/skills/modeltesting"
printf -- '---\nname: modeltesting\ndescription: Benchmark and test LLM model backends.\n---\n# x\nbody: fjallagrasa\n' \
  > "$YMIR_HOME/.agents/skills/modeltesting/SKILL.md"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }
first() { bash "$ROOT/bin/agents/skill-find.sh" "$1" 2>/dev/null | grep -m1 ' · ' | sed 's/\x1b\[[0-9;]*m//g'; }
want() {  # <query> <kind> <name>
  local got; got="$(first "$1")"
  case "$got" in "["*"$2"*" · $3]"*) ok "\"$1\" → $3" ;; *) bad "\"$1\" returned first: ${got:-<nothing>} (wanted $3)" ;; esac
}
want "model testing"       home modeltesting
want "testing model"       home modeltesting
want "batch pr"            door gather
want "gather branches"     door gather
want "merge many prs"      door gather
want "delete old branches" door branch-reap
want "wake queue"          door arm-tell
want "fjallagrasa"         home modeltesting

out="$(bash "$ROOT/bin/agents/skill-find.sh" "zzqq florble" 2>/dev/null)"
if printf '%s' "$out" | grep -q 'three closest' && [ "$(printf '%s\n' "$out" | grep -c '(closest)')" = 3 ]; then
  ok "a query nothing carries names the three closest doors"
else
  bad "a query nothing carries did not name three doors"
fi
exit "$fail"
