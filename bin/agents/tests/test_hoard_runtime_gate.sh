#!/usr/bin/env bash
# test_hoard_runtime_gate.sh — Eir's hoard row refuses runtime artefacts and the retired identity-save
# shelf under hodd/, and its fix moves them to state/ (plan 442, P-0152, P-0197).
#
#   bash bin/agents/tests/test_hoard_runtime_gate.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }

export YMIR_HOME="$T/home"
mkdir -p "$YMIR_HOME/hodd/data" "$YMIR_HOME/hodd/memory/rodd" \
         "$YMIR_HOME/hodd/saves/assistant/seat-a/2026-01-01/identity" "$YMIR_HOME/state"
printf 'lock\n' >"$YMIR_HOME/hodd/memory/rodd/.lock"
printf 'lock\n' >"$YMIR_HOME/hodd/data/backlog.lock"
printf 'card\n' >"$YMIR_HOME/hodd/saves/assistant/seat-a/2026-01-01/identity/card.md"
SCRIPT_DIR="$ROOT/bin/agents"; ROOT_DIR="$ROOT"; CODE_TREE="$T/code"; mkdir -p "$CODE_TREE"
# load only the hoard gate functions from Eir's doctor
eval "$(sed -n '/^_hoard_root()/,/^# Each branch PRINTS/p' "$ROOT/bin/agents/eir-doctor.sh" | sed '$d')"
ROOT="$CODE_TREE"
out="$(hoard_refusals)"
case "$out" in *"hodd/memory/rodd/.lock"*) ok "a lock inside the record is refused" ;; *) bad "lock not refused: $out" ;; esac
case "$out" in *"hodd/data/backlog.lock"*) ok "the backlog lock in the record is refused" ;; *) bad "backlog lock not refused: $out" ;; esac
case "$out" in *"hodd/saves/assistant"*) ok "the retired identity-save shelf is refused" ;; *) bad "saves shelf not refused: $out" ;; esac

f_hoard
out="$(hoard_refusals)"
[ -z "$out" ] && ok "the hoard check is green after the mend" || bad "still refused: $out"
[ -f "$YMIR_HOME/state/retired-runtime/memory/rodd/.lock" ] && ok "the lock was moved to state/retired-runtime" || bad "lock not archived"
[ -f "$YMIR_HOME/state/retired-runtime/data/backlog.lock" ] && ok "the backlog lock was moved to state/retired-runtime" || bad "backlog lock not archived"
[ ! -e "$YMIR_HOME/hodd/memory/rodd/.lock" ] && [ ! -e "$YMIR_HOME/hodd/saves/assistant" ] && ok "nothing runtime is left in the record" || bad "runtime left in the record"
ls -1d "$YMIR_HOME/state/retired/saves-"* >/dev/null 2>&1 && ok "the saves shelf was archived under state/retired" || bad "saves not archived"
exit "$rc"
