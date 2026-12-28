#!/usr/bin/env bash
# test_lore_answer_all_seats.sh — every seat answers "what is Ymir?" from docs/lore.md (the Allfather, by voice, 2026-12-28).
#   1. docs/lore.md still tells what the rule names: Brokk, Eitri/Eindri, Völundr, Yggdrasil, the seven gates
#   2. the core AGENTS.md (every harness loads it), the naming topic and the Hermes soul template carry the rule
#   3. seat-surface.sh --check passes a seat file that carries the rule and refuses one that lost it
# Run: bash tests/test_lore_answer_all_seats.sh   ·   exit 0 all pass, 1 a failure.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
has() { grep -qF -- "$2" "$1" && ok "$3" || bad "$3"; }
KEY='When anyone asks what Ymir is, answer from `docs/lore.md`'
L="$ROOT/docs/lore.md"
has "$L" '**Brokk** works the **bellows**' 'lore: Brokk works the bellows'
has "$L" '**Eitri** (our **Eindri**)' 'lore: Eitri is our Eindri'
has "$L" '**Völundr**, the master of' 'lore: Völundr is the master of the smiths'
has "$L" '**Yggdrasil**' 'lore: Yggdrasil'
has "$L" '### The Seven Gates' 'lore: the seven gates'
for g in Bifrost Hlidskjalf Svartalfaheim Brokk Utgard Yggdrasil Ratatoskr; do
  has "$ROOT/AGENTS.md" "$g" "core names gate $g"
done
has "$ROOT/AGENTS.md" "$KEY" 'core AGENTS.md carries the rule'
has "$ROOT/.agents/assets/agents/contract/lore-and-naming.md" 'answers from `docs/lore.md`' 'naming topic carries the rule'
has "$ROOT/bin/seat/assets/hermes-soul.md.in" 'answer from `docs/lore.md`' 'Hermes soul template carries the rule'
has "$ROOT/bin/seat/seat-surface.sh" 'LORE_KEY=' 'seat-surface renders and checks the rule'

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.pi/agent" "$T/ymirhome/hodd/identity"
printf 'allfather:\n  display: Test Operator\n' > "$T/ymirhome/hodd/identity/operator.yaml"
run_check() { HOME="$T/home" YMIR_HOME="$T/ymirhome" YMIR_HOST=testseat bash "$ROOT/bin/seat/seat-surface.sh" --check 2>&1; }
cp "$ROOT/AGENTS.md" "$T/home/.pi/agent/AGENTS.seat.md"
run_check | grep -qF 'answer "what is Ymir" from docs/lore.md ✓' && ok '--check passes a seat file with the rule' || bad '--check passes a seat file with the rule'
grep -vF "$KEY" "$ROOT/AGENTS.md" > "$T/home/.pi/agent/AGENTS.seat.md"
run_check | grep -qF 'LOST the lore law' && ok '--check refuses a seat file without the rule' || bad '--check refuses a seat file without the rule'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
