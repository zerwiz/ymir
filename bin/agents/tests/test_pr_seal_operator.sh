#!/usr/bin/env bash
# test_pr_seal_operator.sh — the operator's road (plan 401, 2026-12-08, at the Allfather's word: "somebody needs to
# merge also"): his click on Seal in Glitnir merges the PR at once, and every check of the judge's road still holds.
# The harness is test_pr_seal_own.sh's (a fake gh, a fenced home); only the cases differ:
#   green + the head he saw + the house's repository  → exactly one merge, pinned, a written body, a Runes entry, a wake
#   any branch, any posture (his click needs no grant) → merges
#   a repository not in the registry                    → no merge
#   red · pending · draft · hold label · moved head     → no merge
#   state/.seal-hold                                    → no merge
#   a gh identity that is not the operator's            → no merge
#
# Hermetic: the home, the state, the registry, gh and the ledger door are temp files this test writes.
set -u
unset YMIR_ERRAND_ID BROKK_MACHINE_STATE_DIR BROKK_STATE_OVERRIDE BROKK_DATA_OVERRIDE YMIR_DATA_DIR YMIR_MERGE_IDENTITY YMIR_HOARD_LIB_LOADED SEAL_ROAD \
  BROKK_ROOT_OVERRIDE
HERE="${BASH_SOURCE[0]%/*}"
ROOT="$(realpath "$HERE/../../..")"
# The seal (and the check-rollup.py it runs) resolves its own root from BROKK_ROOT_OVERRIDE: a seated
# machine carries that override, and it would point the seal at a RELEASE tree instead of the tree under
# test — measured 2026-12-12, this harness then judged a rollup with the other tree's python.
export BROKK_ROOT_OVERRIDE="$ROOT"
SEAL="$ROOT/bin/agents/pr-seal.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }

HEAD_A=1111111111111111111111111111111111111111
HEAD_B=2222222222222222222222222222222222222222
mkdir -p "$T/bin" "$T/home/hodd/identity" "$T/home/state" "$T/user"
cat >"$T/home/hodd/identity/projects.yaml" <<'YAML'
projects:
  - id: direct
    posture: direct-PR
    git: {host: github.com, owner: acme, repo: direct, default_branch: main}
  - id: closed
    posture: local-only
    git: {host: github.com, owner: acme, repo: closed, default_branch: main}
  - id: granted
    posture: local-only
    author_merge: true
    git: {host: github.com, owner: acme, repo: granted, default_branch: main}
  - id: refused
    posture: direct-PR
    author_merge: false
    git: {host: github.com, owner: acme, repo: refused, default_branch: main}
YAML

cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
F="${FIX:?}"
case "$1 $2" in
  "api user") cat "$F/login" ;;
  "repo view") echo WRITE ;;
  "pr view")
    case " $* " in
      *" mergeCommit "*) echo "feedbeef00000000000000000000000000000000" ;;
      *" -q .body "*) python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("body",""))' "$F/pr.json" ;;
      *" -q .files"*) python3 -c 'import json,sys;[print(f["path"]) for f in json.load(open(sys.argv[1])).get("files",[])]' "$F/pr.json" ;;
      *) cat "$F/pr.json" ;;
    esac ;;
  "issue list") [ -f "$FIX/main-red" ] && cat "$FIX/main-red" || true ;;
  "pr merge") printf 'MERGE %s\n' "$*" >>"$GHLOG" ;;
  *) echo "fake gh: unhandled $*" >&2; exit 1 ;;
esac
GH
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$RUNELOG"\n' >"$T/bin/runes"
chmod +x "$T/bin/gh" "$T/bin/runes"

export PATH="$T/bin:$PATH" HOME="$T/user" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" \
  PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" YMIR_RUNES_DOOR="$T/bin/runes" \
  FIX="$T/fix" GHLOG="$T/gh.log" RUNELOG="$T/runes.log" \
  YMIR_FLEET_REGISTRY="$T/no-fleet.json" YMIR_OPERATOR_GITHUB=acme YMIR_NO_INJECT=1

pr_json() {  # <head> <ci: green|red|pending> [draft] [labels-json] [branch]
  local head="$1" ci="$2" draft="${3:-false}" labels="${4:-[]}" branch="${5:-eindri/widget-fix}" roll
  case "$ci" in
    green)   roll='[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS"}]' ;;
    red)     roll='[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE"}]' ;;
    pending) roll='[{"__typename":"CheckRun","name":"whole-tree","status":"IN_PROGRESS","conclusion":""}]' ;;
  esac
  cat >"$FIX/pr.json" <<JSON
{"number":7,"headRefName":"$branch","headRefOid":"$head","title":"widget: mend the hinge","url":"https://github.com/acme/direct/pull/7",
 "mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","statusCheckRollup":$roll,"isDraft":$draft,"labels":$labels,
 "state":"OPEN","body":"The hinge is mended.","author":{"login":"acme"},"files":[{"path":"src/hinge.py","additions":3,"deletions":1}]}
JSON
}
fresh() {  # a clean state with one errand record
  rm -rf "$T/home/state" "$FIX" "$GHLOG" "$RUNELOG"
  mkdir -p "$T/home/state" "$FIX"
  printf 'acme\n' >"$FIX/login"
  printf 'window=w1:p1\nmode=%s\nworktree=%s\n' "${MODE:-direct-PR}" "$T/work" >"$T/home/state/widget-fix.meta"
}
merges() { local n; n=$(grep -c "^MERGE" "$GHLOG" 2>/dev/null); echo "${n:-0}"; }
git init -q -b eindri/widget-fix "$T/work"
git init -q -b eindri/other-errand "$T/other"
cd "$T/work" || exit 1
own() { bash "$SEAL" own 7 --repo "${1:-acme/direct}" --head "${2:-$HEAD_A}" 2>&1; }

op() { bash "$SEAL" operator 7 --repo "${1:-acme/closed}" --head "${2:-$HEAD_A}" 2>&1; }

echo "pr-seal operator: the operator's click in Glitnir merges at once, under every check of the judge's road"

fresh; pr_json "$HEAD_A" green "false" "[]" "feature/anything"; out="$(op)"
[ "$(merges)" = 1 ] && ok "green + the head he saw merges once, on any branch and posture" || bad "operator merge" "$out"
grep -q -- '--match-head-commit '"$HEAD_A" "$GHLOG" 2>/dev/null && ok "the merge is pinned to the head he saw" || bad "merge not pinned" "$(cat "$GHLOG" 2>/dev/null)"
grep -q "operator's own click in Glitnir" "$GHLOG" && ok "the merge body names the operator's click" || bad "body does not name the operator's road" "$(cat "$GHLOG")"
grep -q "operator sealed acme/closed PR #7" "$RUNELOG" 2>/dev/null && ok "one Runes entry names the operator's seal" || bad "no Runes entry" "$(cat "$RUNELOG" 2>/dev/null)"
grep -q "sealed by the operator in Glitnir" "$T/home/state/.wake-queue" 2>/dev/null && ok "the arm is woken: main moved" || bad "no wake line"
printf '%s\n' "$out" | grep -q '^sealed\[1\]' && ok "the door prints the sealed row the hall reads" || bad "no sealed row" "$out"

fresh; pr_json "$HEAD_A" green; out="$(op someone/else)"
[ "$(merges)" = 0 ] && ok "a repository outside the registry never merges" || bad "foreign repo merged" "$out"
printf '%s\n' "$out" | grep -q "not the house's" && ok "the refusal names it" || bad "refusal unnamed" "$out"

fresh; pr_json "$HEAD_A" red; out="$(op)"; rc=$?
[ "$(merges)" = 0 ] && ok "a red gate never merges" || bad "red merged" "$out"
fresh; pr_json "$HEAD_A" pending; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s\n' "$out" | grep -q "pending gate" && ok "a pending gate never merges, and says so" || bad "pending merged or unnamed" "$out"
fresh; pr_json "$HEAD_A" green true; out="$(op)"
[ "$(merges)" = 0 ] && ok "a draft never merges" || bad "draft merged" "$out"
fresh; pr_json "$HEAD_A" green false '[{"name":"hold"}]'; out="$(op)"
[ "$(merges)" = 0 ] && ok "a hold label never merges" || bad "hold merged" "$out"
fresh; pr_json "$HEAD_B" green; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s\n' "$out" | grep -q "head moved" && ok "a head that moved since he looked never merges" || bad "moved head merged" "$out"
fresh; pr_json "$HEAD_A" green; printf 'moving house\n' >"$T/home/state/.seal-hold"; out="$(op)"
[ "$(merges)" = 0 ] && ok "state/.seal-hold merges nothing" || bad "hold file ignored" "$out"
fresh; pr_json "$HEAD_A" green; printf '42\n' >"$FIX/main-red"; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "main is red" && ok "a red main (main-red issue) blocks every merge" || bad "main-red issue did not block" "$out"
fresh; pr_json "$HEAD_A" green; printf 'someone-else\n' >"$FIX/login"; out="$(op)"
[ "$(merges)" = 0 ] && ok "a gh identity that is not the operator's never merges" || bad "wrong identity merged" "$out"
fresh; pr_json "$HEAD_A" green; out="$(SEAL_ROAD=author bash "$SEAL" operator 7 --repo acme/closed --head "$HEAD_A" 2>&1)"
[ "$(merges)" = 1 ] && ok "the road is set by the verb, never by the caller's environment" || bad "env changed the road" "$out"

printf 'pr-seal operator: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
