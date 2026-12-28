#!/usr/bin/env bash
# test_lore_answer_all_seats.sh — every seat answers "what is Ymir?" from docs/lore.md (the Allfather, by voice, 2026-12-28).
#   1. docs/lore.md still tells what the rule names: Brokk, Eitri/Eindri, Völundr, Yggdrasil, the seven gates
#   2. the core AGENTS.md (every harness loads it), the naming topic and the Hermes soul template carry the rule
#   3. seat-surface.sh renders the rule into the Hermes .hermes.md and SOUL.md, and --check passes or refuses them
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
has "$ROOT/bin/seat/assets/hermes-soul.md.in" "$KEY" 'Hermes soul template carries the rule'
has "$ROOT/bin/seat/seat-surface.sh" 'LORE_KEY=' 'seat-surface renders and checks the rule'

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.pi/agent" "$T/ymirhome/hodd/identity"
printf 'allfather:\n  display: Test Operator\n' > "$T/ymirhome/hodd/identity/operator.yaml"
run_check() { HOME="$T/home" YMIR_HOME="$T/ymirhome" YMIR_HOST=testseat bash "$ROOT/bin/seat/seat-surface.sh" --check 2>&1; }
cp "$ROOT/AGENTS.md" "$T/home/.pi/agent/AGENTS.seat.md"
run_check | grep -qF 'answer "what is Ymir" from docs/lore.md ✓' && ok '--check passes a seat file with the rule' || bad '--check passes a seat file with the rule'
grep -vF "$KEY" "$ROOT/AGENTS.md" > "$T/home/.pi/agent/AGENTS.seat.md"
run_check | grep -qF 'LOST the lore law' && ok '--check refuses a seat file without the rule' || bad '--check refuses a seat file without the rule'

# ── 3. the Hermes surfaces: render and check in a sandbox repo root and HOME ────────────────
# A copy of the tree's own script, a throwaway ROOT so .hermes.md and the seat files are never
# written in the real tree; the render and the check are this tree's code.
R="$T/repo"
mkdir -p "$R/bin/seat/assets" "$R/bin/agents" "$R/bin/gates" "$R/.agents/agents" "$R/.pi" "$R/RULES" "$T/shome/.pi/agent" "$T/shome/.hermes"
cp "$ROOT/bin/seat/seat-surface.sh" "$R/bin/seat/"
cp "$ROOT/bin/seat/assets/hermes-soul.md.in" "$R/bin/seat/assets/"
cp "$ROOT/bin/agents/seat-identity.sh" "$R/bin/agents/"
cp "$ROOT/bin/gates/loud-stop.sh" "$R/bin/gates/"
cp "$ROOT/AGENTS.md" "$R/AGENTS.md"
chmod +x "$R/bin/seat/seat-surface.sh" "$R/bin/agents/seat-identity.sh"
cat > "$T/ymirhome/hodd/identity/seats.yaml" <<'YAML'
fleet:
  name: test fleet
  house: test house
seats:
  testseat:
    primary: forseti
    role: ledger
    status: sealed
    machine_agent:
      name: Testmar
      role: the keeper
YAML
env HOME="$T/shome" YMIR_HOME="$T/ymirhome" YMIR_HOST=testseat bash "$R/bin/seat/seat-surface.sh" >/dev/null 2>&1
has "$R/.hermes.md" "$KEY" 'rendered Hermes .hermes.md carries the rule'
has "$T/shome/.hermes/SOUL.md" "$KEY" 'rendered Hermes SOUL.md carries the rule'
check_sb() { HOME="$T/shome" YMIR_HOME="$T/ymirhome" YMIR_HOST=testseat bash "$R/bin/seat/seat-surface.sh" --check 2>&1; }
out="$(check_sb)"; rc=$?
[ "$rc" -eq 0 ] && ok '--check passes the rendered Hermes surfaces' || bad "--check passes the rendered Hermes surfaces (rc=$rc)"
printf '%s' "$out" | grep -qF '.hermes.md tells every seat to answer "what is Ymir" from docs/lore.md ✓' && ok '--check verifies .hermes.md carries the rule' || bad '--check verifies .hermes.md carries the rule'
printf '%s' "$out" | grep -qF 'SOUL.md tells every seat to answer "what is Ymir" from docs/lore.md ✓' && ok '--check verifies SOUL.md carries the rule' || bad '--check verifies SOUL.md carries the rule'

cp "$R/.hermes.md" "$T/hermes.bak"
grep -vF "$KEY" "$T/hermes.bak" > "$R/.hermes.md"
out="$(check_sb)"; rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -qF '.hermes.md LOST the lore law' && ok '--check refuses .hermes.md without the rule' || bad "--check refuses .hermes.md without the rule (rc=$rc)"
cp "$T/hermes.bak" "$R/.hermes.md"

cp "$T/shome/.hermes/SOUL.md" "$T/soul.bak"
grep -vF "$KEY" "$T/soul.bak" > "$T/shome/.hermes/SOUL.md"
out="$(check_sb)"; rc=$?
[ "$rc" -ne 0 ] && printf '%s' "$out" | grep -qF 'SOUL.md LOST the lore law' && ok '--check refuses SOUL.md without the rule' || bad "--check refuses SOUL.md without the rule (rc=$rc)"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
