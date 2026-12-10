#!/usr/bin/env bash
# test_home_contract_parse.sh — `.agents/home-contract.yaml` is one YAML document a strict parser reads
# without a repeated key, and the rows plan 403 touched say what they must say.
#
# WHY. Plan 403 added the reap watch's repo list to the contract, and the row was spliced INTO the
# `config/cron.yaml` row: cron lost its `door`/`required`/`why`, `reap-repos.txt` parsed with
# `required: true`, and both rows carried duplicate keys — a file that reads like two rows and seeds
# like one (RULES/42: the contract is the one place a home's files are named). The keep list (plan 403
# §6.4) is a third row in the same neighbourhood, so it is held to the same bar.
#
# Both readers are asked, because they can disagree:
#   · a STRICT YAML parse (a key repeated in one row is a finding, not "the last one wins");
#   · `bin/engine/home-seed.sh --list`, the contract's one parser, so the seeder sees what this test sees.
#
# Exit: 0 clean · 1 a finding · 2 usage.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTRACT="$ROOT/.agents/home-contract.yaml"

case "${1-}" in
  -h|--help) printf '%s\n' 'test_home_contract_parse.sh — the home contract parses as one YAML document, with no repeated key and every plan-403 row whole.'; exit 0 ;;
  "" ) ;;
  * ) printf 'error: no arguments taken\n' >&2; exit 2 ;;
esac

FAILS=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }

[ -r "$CONTRACT" ] || { bad "the contract is readable"; printf 'test_home_contract_parse: %s failed\n' "$FAILS"; exit 1; }

# ── 1 · the strict parse: a repeated key is the fault, never "the last value" ───────────────────
parsed="$(python3 - "$CONTRACT" <<'PY' 2>&1
import sys, yaml

path = sys.argv[1]
dups = []

class Strict(yaml.SafeLoader):
    pass

def mapping(loader, node, deep=False):
    keys = []
    for k, _v in node.value:
        key = loader.construct_object(k, deep=deep)
        if key in keys:
            dups.append((key, k.start_mark.line + 1))
        keys.append(key)
    return yaml.SafeLoader.construct_mapping(loader, node, deep)

Strict.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)

try:
    doc = yaml.load(open(path, encoding="utf-8"), Loader=Strict)
except yaml.YAMLError as e:
    print("unparseable: %s" % e)
    raise SystemExit(1)

if dups:
    for key, line in dups:
        print("repeated key %r at line %d" % (key, line))
    raise SystemExit(1)

rows = {r.get("path"): r for r in (doc or {}).get("contract") or []}

def expect(p, **want):
    row = rows.get(p)
    if row is None:
        print("no row for %s" % p)
        return 1
    bad = 0
    for k, v in want.items():
        if row.get(k) != v:
            print("%s: %s is %r, must be %r" % (p, k, row.get(k), v))
            bad = 1
    return bad

bad = 0
bad |= expect("config/cron.yaml", kind="defaulted", door="-", required=True)
bad |= expect("config/reap-repos.txt", kind="defaulted", door="-", required=False)
bad |= expect("config/reap-keep.txt", kind="defaulted", door="-", required=False)
for p in ("config/cron.yaml", "config/reap-repos.txt", "config/reap-keep.txt"):
    if not (rows.get(p) or {}).get("why"):
        print("%s has no why" % p); bad = 1
raise SystemExit(1 if bad else 0)
PY
)" && ok "the contract parses as one YAML document, with no repeated key, and every plan-403 row whole" \
   || { bad "the contract does not parse clean: $(printf '%s' "$parsed" | tr '\n' ' ')"; }

# ── 2 · the parser that seeds a home sees the same rows ─────────────────────────────────────────
list="$(bash "$ROOT/bin/engine/home-seed.sh" --list 2>/dev/null)" || true
cron="$(printf '%s\n' "$list" | awk -F'\t' '$1=="config/cron.yaml"{print $0}')"
reap="$(printf '%s\n' "$list" | awk -F'\t' '$1=="config/reap-repos.txt"{print $0}')"
keep="$(printf '%s\n' "$list" | awk -F'\t' '$1=="config/reap-keep.txt"{print $0}')"
case "$cron" in
  *$'\t'"true") ok "the seeder reads config/cron.yaml as required" ;;
  *) bad "the seeder reads config/cron.yaml as ${cron##*$'\t'}" ;;
esac
case "$reap" in
  *$'\t'"false") ok "the seeder reads config/reap-repos.txt as not required" ;;
  *) bad "the seeder reads config/reap-repos.txt as ${reap##*$'\t'}" ;;
esac
case "$keep" in
  *$'\t'"false") ok "the seeder reads config/reap-keep.txt as not required" ;;
  *) bad "the seeder reads config/reap-keep.txt as ${keep##*$'\t'}" ;;
esac

[ "$FAILS" = 0 ] && printf 'test_home_contract_parse: all passed\n' || printf 'test_home_contract_parse: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
