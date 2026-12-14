#!/usr/bin/env bash
# test_context_gauge.sh — how much a seat loads before it reads its task, and whether that is right (plan 358,
# Part 1). A planted user and project; every name is invented.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/records/context-gauge.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
U="$T/u"; P="$T/proj"; H="$T/home"
mkdir -p "$U/.claude/skills/one" "$P/.claude/skills/two" "$P/shared" "$H/config"
export HOME="$U" YMIR_HOME="$H"
line() { local i; for i in $(seq 1 "$1"); do echo "a rule line number $i about how this seat works and why"; done; }
printf '# seat\n@%s/shared/core.md\n' "$P" >"$U/.claude/CLAUDE.md"
printf '@AGENTS.md\n' >"$P/CLAUDE.md"; printf '# law\n@shared/core.md\n' >"$P/AGENTS.md"
line 100 >"$P/shared/core.md"
printf -- '---\nname: one\ndescription: does one thing\n---\n' >"$U/.claude/skills/one/SKILL.md"
printf -- '---\nname: two\ndescription: does another thing\n---\n' >"$P/.claude/skills/two/SKILL.md"
printf '{"mcpServers":{"used":{},"idle":{}}}\n' >"$U/.claude.json"
key="$(printf '%s' "$P" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$U/.claude/projects/$key"
printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__used__read"}]}}\n' >"$U/.claude/projects/$key/s.jsonl"
cat >"$H/config/context-budget.yaml" <<'Y'
kinds:
  coder:
    contract: {floor: 100, ceiling: 100000}
    skills:   {floor: 0,   ceiling: 1000}
    mcp:      {floor: 0,   ceiling: 5}
    brief:    {floor: 50,  ceiling: 4000}
Y
out="$(bash "$DOOR" --dir "$P" --kind coder 2>&1)"; rc=$?
t "a file loaded twice is bloat and named"   bash -c 'grep -q "core.md" <<<"$1" && grep -q "bloat" <<<"$1"' _ "$out"
t "a server never called is named"           bash -c 'grep -q "never called: idle" <<<"$1"' _ "$out"
t "no brief is too little"                   bash -c 'grep -q "\"brief\".*too-little" <<<"$1"' _ "$out"
t "a finding exits 1"                        [ "$rc" = 1 ]
j="$(bash "$DOOR" --dir "$P" --kind coder --json 2>/dev/null)"
t "both shelves are counted"                 bash -c '[ "$(jq -r ".sources.skills.items|length" <<<"$1")" = 2 ]' _ "$j"
printf '@AGENTS.md\n' >"$P/CLAUDE.md"; printf '# law\n' >"$P/AGENTS.md"; printf '{"mcpServers":{"used":{}}}\n' >"$U/.claude.json"
line 20 >"$T/brief.md"
out="$(bash "$DOOR" --dir "$P" --kind coder --brief "$T/brief.md" 2>&1)"; rc=$?
t "a lean seat is viable and exits 0"        bash -c '[ "$2" = 0 ] && ! grep -qE "bloat|too-little" <<<"$1"' _ "$out" "$rc"
bash "$DOOR" --dir "$P" --kind nobody >/dev/null 2>&1; rc=$?
t "an unknown kind is refused"               [ "$rc" = 2 ]
t "the shipped budget covers every kind it names" bash -c 'YMIR_HOME="$2" bash "$1" --dir "$2" --kind helm --json | jq -e .sources.contract' _ "$DOOR" "$T/empty"
printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
