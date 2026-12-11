#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; ROOT="$(cd "$HERE/.." && pwd)"
DOOR="$ROOT/bin/agents/seat-identity.sh"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
bad(){ FAIL=$((FAIL+1)); printf 'FAIL %s — %s\n' "$1" "${2-}"; }
check(){ local n=$1; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
refute(){ local n=$1; shift; if "$@" >/dev/null 2>&1; then bad "$n" "expected failure"; else ok "$n"; fi; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME/.pi/agent/extensions"
export YMIR_HOME="$TMP/ymir"; mkdir -p "$YMIR_HOME/hodd/identity" "$YMIR_HOME/hodd/data/agent-cards"
HOST="$(hostname -s)"
cat > "$YMIR_HOME/hodd/identity/seats.yaml" <<YAML
version: 1
seats:
  seat-a: {primary: counsellor, role: counsellor, status: proposed}
  $HOST:  {primary: brokk, role: tester, status: proposed}
YAML

check "list prints a seat" bash -c "'$DOOR' --list | grep -q 'seat-a'"
check "name resolves for any seat" bash -c "[ \"\$('$DOOR' seat-a)\" = counsellor ]"
check "unknown host is refused" bash -c "! '$DOOR' nope"
check "ensure installs this host" bash -c "'$DOOR' --ensure '$HOST' >/dev/null; test -f '$HOME/.pi/agent/extensions/.ymir-seat'"
check "check passes after install" bash -c "'$DOOR' --check '$HOST' | grep -q ok"
refute "set without a name is refused" "$DOOR" set "$HOST"
check "names lists the naming law" bash -c "'$DOOR' --names | grep -qx brokk"
refute "a name outside the naming law is refused" "$DOOR" set "$HOST" NotAGod tester
check "set seals a new name" "$DOOR" set "$HOST" brokk tester
check "set updated the roster" bash -c "grep -q 'sealed' '$YMIR_HOME/hodd/identity/seats.yaml'"
check "render writes the identity" bash -c "'$DOOR' --render '$HOST' >/dev/null; grep -q 'This seat: $HOST' '$HOME/.pi/agent/AGENTS.seat.md'"
check "render includes the shared contract" bash -c "grep -q 'Ymir — the agent contract (core)' '$HOME/.pi/agent/AGENTS.seat.md'"
# plan 369 item 7: Claude's seat file carries the header and IMPORTS the core, never a pasted copy
check "render writes the Claude seat file with the header" bash -c "grep -q 'Name him in every answer' '$HOME/.pi/agent/CLAUDE.seat.md'"
check "the Claude seat file imports the core once" bash -c "[ \"\$(grep -c '^@/.*AGENTS.md\$' '$HOME/.pi/agent/CLAUDE.seat.md')\" = 1 ] && ! grep -q 'Ymir — the agent contract (core)' '$HOME/.pi/agent/CLAUDE.seat.md'"
# plan 259 §15.9 item 2: the operator's own instructions ride after the core, in both renders
printf 'Answer in Swedish when asked in Swedish.\n' > "$YMIR_HOME/hodd/identity/instructions.md"
printf 'This seat keeps the GPU free after 22:00.\n' > "$YMIR_HOME/hodd/identity/instructions.$HOST.md"
"$DOOR" --render "$HOST" >/dev/null 2>&1
check "render carries the instructions for every seat" grep -q 'Answer in Swedish when asked in Swedish.' "$HOME/.pi/agent/AGENTS.seat.md"
check "render carries this seat's own instructions" grep -q 'This seat keeps the GPU free after 22:00.' "$HOME/.pi/agent/AGENTS.seat.md"
check "the Claude render carries them after its import" bash -c "awk '/^@\//{i=1} i&&/Answer in Swedish/{f=1} END{exit !f}' '$HOME/.pi/agent/CLAUDE.seat.md'"
check "they come after the core, never before it" bash -c "awk '/Ymir — the agent contract \(core\)/{c=NR} /The operator.s own instructions/{o=NR} END{exit !(c && o && o>c)}' '$HOME/.pi/agent/AGENTS.seat.md'"
check "the header still names the seat on line 4" bash -c "sed -n 2p '$HOME/.pi/agent/AGENTS.seat.md' | grep -q 'This seat: $HOST'"
rm -f "$YMIR_HOME/hodd/identity/instructions.md" "$YMIR_HOME/hodd/identity/instructions.$HOST.md"
"$DOOR" --render "$HOST" >/dev/null 2>&1
refute "no instructions file, no section" grep -q "The operator's own instructions" "$HOME/.pi/agent/AGENTS.seat.md"
check "another host is not installed locally" bash -c "'$DOOR' --install seat-a | grep -q skipped"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
