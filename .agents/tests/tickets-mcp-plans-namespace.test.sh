#!/usr/bin/env bash
# tickets-mcp-plans-namespace.test.sh — skuld's plans_list answers a short namespace, and its
# empty-shelf path does not crash (plan 405, F12).
#
# Measured 2026-12-10: `plans_list` with namespace `ymir` matched no shelf (the namespace is
# `<realm>/ymir`), and the "no plans" answer then threw `LEDGER_HOME is not defined` —
# server.mjs used a name ledger.mjs exports but never imported it.
#   1. every ledger name server.mjs uses is imported from ledger.mjs;
#   2. the namespace match (ledgerMatch) takes the full namespace, its realm, or its project;
#   3. it never matches a mere substring of a segment.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$ROOT/tools/tickets-mcp/server.mjs"; L="$ROOT/tools/tickets-mcp/ledger.mjs"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }
command -v node >/dev/null 2>&1 || { printf '1..0 # skip node is absent\n'; exit 0; }

imported="$(sed -n 's/^import {\(.*\)} from "\.\/ledger\.mjs";$/\1/p' "$S" | tr ',' '\n' | tr -d ' ')"
for name in $(sed -n 's/^export {\(.*\)};$/\1/p' "$L" | tr ',' '\n' | tr -d ' '); do
  if grep -v '^import ' "$S" | grep -qw "$name"; then
    printf '%s\n' "$imported" | grep -qx "$name" && ok "server.mjs imports $name, which it uses" || bad "server.mjs uses $name without importing it"
  fi
done

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/svartalfaheim/realmone/projects/projx/plans" "$T/svartalfaheim/realmtwo/projects/projxy/plans"
printf '# Plan 1 - one\nStatus: open\n' > "$T/svartalfaheim/realmone/projects/projx/plans/1-one.md"
printf '# Plan 2 - two\nStatus: open\n' > "$T/svartalfaheim/realmtwo/projects/projxy/plans/2-two.md"
out="$(cd "$T" && YMIR_HOME="$T" node --input-type=module -e "
const m = await import('file://$L');
if (typeof m.ledgerMatch !== 'function') { console.log('NO ledgerMatch'); process.exit(0); }
const n = (q) => m.ledgerPlans().filter(r => m.ledgerMatch(r.ns, q)).map(r => r.num).join(',');
console.log(['realmone/projx','projx','realmone','proj','projxy'].map(q => q + '=' + n(q)).join(' '));
" 2>&1)"
case "$out" in *"NO ledgerMatch"*) bad "ledger.mjs exports no ledgerMatch" ;; esac
printf '%s' "$out" | grep -q 'realmone/projx=1 ' && ok "the full namespace matches" || bad "full: $out"
printf '%s' "$out" | grep -q ' projx=1 ' && ok "the project alone matches (ymir finds <realm>/ymir)" || bad "project: $out"
printf '%s' "$out" | grep -q ' realmone=1 ' && ok "the realm alone matches" || bad "realm: $out"
printf '%s' "$out" | grep -q ' proj= ' && ok "a fragment of a segment matches nothing" || bad "fragment: $out"
printf '%s' "$out" | grep -q ' projxy=2$' && ok "a longer project name is its own" || bad "projxy: $out"
grep -q 'ledgerMatch(r.ns' "$S" && ok "plans_list filters through ledgerMatch" || bad "plans_list does not use ledgerMatch"

[ "$fail" = 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
