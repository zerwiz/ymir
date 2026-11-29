#!/usr/bin/env bash
# test_figures.sh — the roster door lists every figure once, joined from the tables it is given, and names no copy.
# Nothing real is read: an invented home, roles table, cards and project registry in a temp folder.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/agents/figures.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home"; unset YMIR_HOARD
mkdir -p "$T/home/hodd/identity" "$T/cards"
cat > "$T/roles.yaml" <<'Y'
roles:
  smith:  { figure: alpha, craft: "code" }
  scribe: { figure: alpha, craft: "words" }
  scout:  { figure: beta,  craft: "recon" }
Y
printf -- '---\nname: alpha\nnorse_name: Alpha\ndescriptor: the first\ndescription: "Does the work."\n---\nbody\n' > "$T/cards/alpha.md"
printf -- '---\nname: gamma\ndescription: "A card with no role."\n---\n' > "$T/cards/gamma.md"
printf 'projects:\n- id: one\n  name: One\n  repo: /somewhere/private\n' > "$T/home/hodd/identity/projects.yaml"
export YMIR_ROLES_YAML="$T/roles.yaml" YMIR_FIGURE_CARDS="$T/cards"

out="$(bash "$DOOR" --json)" || bad "the door answers" "$out"
check() { printf '%s' "$out" | python3 -I -c "import json,sys; d=json.load(sys.stdin); f={x['figure']:x for x in d['figures']}; sys.exit(0 if ($1) else 1)"; }
check "sorted(f) == ['alpha','beta','gamma'] and len(d['figures']) == 3" && good "every figure once, from roles and cards" || bad "figures" "$out"
check "f['alpha']['roles'] == ['smith','scribe'] and f['alpha']['crafts'] == ['code','words']" && good "a figure with two roles is one row" || bad "roles" "$out"
check "f['alpha']['name'] == 'Alpha' and f['alpha']['description'] == 'Does the work.' and f['beta']['name'] == 'Beta'" && good "names and words come from the cards" || bad "cards" "$out"
check "d['projects'] == [{'id':'one','name':'One'}]" && good "projects carry id and name only" || bad "projects" "$out"
bash "$DOOR" | head -1 | grep -q '^figures\[3\]' && good "the plain form is a table" || bad "toon"
YMIR_ROLES_YAML="$T/none" bash "$DOOR" --json >/dev/null 2>&1; [ $? = 1 ] && good "a missing table is refused" || bad "missing table"
bash "$DOOR" --nope >/dev/null 2>&1; [ $? = 2 ] && good "an unknown flag is usage" || bad "usage"

printf '%s passed, %s failed\n' "$ok" "$fail"
[ "$fail" -eq 0 ]
