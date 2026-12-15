#!/usr/bin/env bash
# test_pr_seal_own.sh — the author's road: a worker merges its OWN clean PR, only where the registry grants it
# (RULES/08, appended 2026-12-05, at the Allfather's word: "reviewers and pr workers need to be able to do that").
#
# A fake gh drives bin/agents/pr-seal.sh `own`. Every case asserts what reached GitHub (the fake's log):
#   direct-PR posture + green + eindri/<errand> branch  → exactly one merge, a written body, a Runes entry, a wake
#   a posture that grants nothing                       → no merge
#   author_merge: true on a local-only row              → merges
#   author_merge: false on a direct-PR row              → no merge
#   a branch that is not eindri/<errand>                → no merge
#   an errand this machine never launched               → no merge
#   a caller standing on another branch                 → no merge
#   red · pending · draft · hold label · moved head     → no merge
#   state/.seal-hold                                    → no merge
#   a gh identity that is not the operator's            → no merge
#   a worker profile still denies every raw merge, and does not deny the door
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

echo "pr-seal own: a worker merges its own clean PR, where the registry grants it"

fresh; pr_json "$HEAD_A" green; out="$(own)"
[ "$(merges)" = 1 ] && ok "direct-PR + green + errand branch merges once" || bad "direct-PR merge" "$out"
grep -q -- '--match-head-commit '"$HEAD_A" "$GHLOG" 2>/dev/null && ok "the merge is pinned to the head the worker named" || bad "merge not pinned to the head" "$(cat "$GHLOG" 2>/dev/null)"
grep -q "own author" "$GHLOG" && ok "the merge body says it was the author's road" || bad "body does not name the author's road"
grep -q "author merged its own" "$RUNELOG" 2>/dev/null && ok "one Runes entry names the author's road" || bad "no Runes entry"
grep -q "merged by its own author" "$T/home/state/.wake-queue" 2>/dev/null && ok "the arm is woken to review what merged" || bad "no wake line for the arm"

fresh; pr_json "$HEAD_A" green; out="$(own acme/closed)"
[ "$(merges)" = 0 ] && ok "a local-only posture with no grant does not merge" || bad "closed posture merged" "$out"
printf '%s\n' "$out" | grep -q "no author grant" && ok "the refusal names the missing grant" || bad "refusal unnamed" "$out"

fresh; pr_json "$HEAD_A" green; out="$(own acme/granted)"
[ "$(merges)" = 1 ] && ok "author_merge: true on a local-only row merges" || bad "granted row did not merge" "$out"

fresh; pr_json "$HEAD_A" green; out="$(own acme/refused)"
[ "$(merges)" = 0 ] && ok "author_merge: false beats a direct-PR posture" || bad "refused row merged" "$out"

fresh; pr_json "$HEAD_A" green "false" "[]" "feature/not-an-errand"; out="$(own)"
[ "$(merges)" = 0 ] && ok "a branch that is not eindri/<errand> never merges" || bad "foreign branch merged" "$out"

fresh; rm -f "$T/home/state/widget-fix.meta"; pr_json "$HEAD_A" green; out="$(own)"
[ "$(merges)" = 0 ] && ok "an errand this machine never launched never merges" || bad "unknown errand merged" "$out"

fresh; pr_json "$HEAD_A" red; out="$(own)"
[ "$(merges)" = 0 ] && ok "a red gate never merges" || bad "red merged" "$out"
fresh; pr_json "$HEAD_A" pending; out="$(own)"
[ "$(merges)" = 0 ] && ok "a pending gate never merges" || bad "pending merged" "$out"
fresh; pr_json "$HEAD_A" green true; out="$(own)"
[ "$(merges)" = 0 ] && ok "a draft never merges" || bad "draft merged" "$out"
fresh; pr_json "$HEAD_A" green false '[{"name":"hold"}]'; out="$(own)"
[ "$(merges)" = 0 ] && ok "a hold label never merges" || bad "hold merged" "$out"
fresh; pr_json "$HEAD_B" green; out="$(own)"
[ "$(merges)" = 0 ] && ok "a head that moved never merges" || bad "moved head merged" "$out"
fresh; pr_json "$HEAD_A" green; printf 'moving house\n' >"$T/home/state/.seal-hold"; out="$(own)"
[ "$(merges)" = 0 ] && ok "state/.seal-hold merges nothing" || bad "hold file ignored" "$out"
fresh; pr_json "$HEAD_A" green; printf '42\n' >"$FIX/main-red"; out="$(own)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "main is red" && ok "a red main (main-red issue) blocks the author's road too" || bad "main-red issue did not block own" "$out"
fresh; pr_json "$HEAD_A" green; printf 'someone-else\n' >"$FIX/login"; out="$(own)"
[ "$(merges)" = 0 ] && ok "a gh identity that is not the operator's never merges" || bad "wrong identity merged" "$out"

fresh; pr_json "$HEAD_A" green; out="$(cd "$T/other" && own)"
[ "$(merges)" = 0 ] && ok "a checkout on another branch cannot merge this errand's PR" || bad "another worker's PR merged" "$out"

fresh; pr_json "$HEAD_A" green; git -C "$T/other" symbolic-ref HEAD refs/heads/eindri/widget-fix
out="$(cd "$T/other" && own)"
git -C "$T/other" symbolic-ref HEAD refs/heads/eindri/other-errand
[ "$(merges)" = 0 ] && ok "a forged HEAD in another worktree cannot merge this errand's PR" || bad "forged HEAD merged" "$out"
fresh; pr_json "$HEAD_A" green; out="$(YMIR_ERRAND_ID=other-errand own)"
[ "$(merges)" = 0 ] && ok "a seat of another errand cannot merge it" || bad "another seat merged" "$out"

for m in batch local-only no-mistakes; do
  MODE=$m fresh; pr_json "$HEAD_A" green; out="$(own)"
  [ "$(merges)" = 0 ] && ok "an errand in mode $m never merges its own PR" || bad "mode $m merged" "$out"
done
fresh; sed -i '/^mode=/d' "$T/home/state/widget-fix.meta"; pr_json "$HEAD_A" green; out="$(own)"
[ "$(merges)" = 0 ] && ok "an errand record with no mode never merges" || bad "no-mode merged" "$out"

# a mistyped door ends at once; it never spins
for args in "own 7 --repo" "own 7 --head" "seal 7 --repo" "seal 7 --head" "seal 7 --review"; do
  timeout 5 bash "$SEAL" $args >/dev/null 2>&1; rc=$?
  [ "$rc" = 2 ] && ok "pr-seal.sh $args ends with a usage error" || bad "pr-seal.sh $args: rc=$rc"
done

# the caller's environment cannot widen the judge's road into the author's, nor the author's into anything else
fresh; pr_json "$HEAD_A" green; out="$(SEAL_ROAD=author bash "$SEAL" seal 7 --repo acme/closed --head "$HEAD_A" 2>&1)"
[ "$(merges)" = 0 ] && ok "SEAL_ROAD=author only ever adds checks to the judge's road" || bad "env widened a road" "$out"

# the worker profile: raw merges stay denied, and the door is not among the denials
python3 - "$ROOT/.agents/harnesses/claude-worker.settings.json" <<'PY' && ok "the worker profile still denies every raw merge and leaves the author's door open" || bad "worker profile"
import json, sys
deny = json.load(open(sys.argv[1]))["permissions"]["deny"]
assert any("pr merge" in d for d in deny), "raw pr merge no longer denied"
assert any("pulls/*/merge" in d for d in deny), "REST merge no longer denied"
assert any("pr-seal.sh seal" in d for d in deny), "the seal door lost its denial"
cmd = "bash bin/agents/pr-seal.sh own 7 --repo acme/direct --head abc"
import fnmatch
for d in deny:
    if d.startswith("Bash(") and d.endswith(")"):
        pat = d[5:-1].replace(":*", "*")
        assert not fnmatch.fnmatch(cmd, pat), f"the author's door is denied by {d}"
PY

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
