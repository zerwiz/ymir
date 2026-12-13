#!/usr/bin/env bash
# test_pr_seal_local_ci.sh — a `local-ci` commit status is a check the seal counts (2026-12-12).
#
# Hosted CI is off on the private repositories, so their PRs carry one check only: the free commit status
# bin/forge/local-ci.sh posts, which gh's `statusCheckRollup` reports as a StatusContext. The seal must
# read it like any check:
#   local-ci=success                       → green: the operator's road merges, the watch says green
#   local-ci=failure / error               → red: no merge, and the refusal names local-ci
#   local-ci=pending                       → pending: no merge
#   an older pending beside a newer success (the pass's own pending, then its verdict) → green
#   no status at all                       → "no checks", never green
# The harness is test_pr_seal_operator.sh's: a fake gh, a fenced home, nothing reaches GitHub.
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
mkdir -p "$T/bin" "$T/home/hodd/identity" "$T/home/state" "$T/user"
cat >"$T/home/hodd/identity/projects.yaml" <<'YAML'
projects:
  - id: closed
    posture: local-only
    git: {host: github.com, owner: acme, repo: closed, default_branch: main}
YAML
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
F="${FIX:?}"
case "$1 $2" in
  "api user") cat "$F/login" ;;
  "repo view") echo WRITE ;;
  "pr list") printf '[%s]\n' "$(cat "$F/pr.json")" ;;
  "pr view")
    case " $* " in
      *" mergeCommit "*) echo "feedbeef00000000000000000000000000000000" ;;
      *" -q .body "*) python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("body",""))' "$F/pr.json" ;;
      *" -q .files"*) python3 -c 'import json,sys;[print(f["path"]) for f in json.load(open(sys.argv[1])).get("files",[])]' "$F/pr.json" ;;
      *) cat "$F/pr.json" ;;
    esac ;;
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

pr_json() {  # <rollup-json>
  cat >"$FIX/pr.json" <<JSON
{"number":7,"headRefName":"feature/hinge","headRefOid":"$HEAD_A","title":"widget: mend the hinge","url":"https://github.com/acme/closed/pull/7",
 "mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","statusCheckRollup":$1,"isDraft":false,"labels":[],
 "state":"OPEN","body":"The hinge is mended.","author":{"login":"acme"},"files":[{"path":"src/hinge.py","additions":3,"deletions":1}]}
JSON
}
lci() { printf '{"__typename":"StatusContext","context":"local-ci","state":"%s","startedAt":"%s"}' "$1" "${2:-2026-12-12T10:00:00Z}"; }
fresh() { rm -rf "$T/home/state" "$FIX" "$GHLOG" "$RUNELOG"; mkdir -p "$T/home/state" "$FIX"; printf 'acme\n' >"$FIX/login"; }
merges() { local n; n=$(grep -c "^MERGE" "$GHLOG" 2>/dev/null); echo "${n:-0}"; }
op() { bash "$SEAL" operator 7 --repo acme/closed --head "$HEAD_A" 2>&1; }
watch_ci() { bash "$SEAL" watch 2>&1 | awk -F'","' '/^  "#7"/{print $3}'; }

echo "pr-seal: a local-ci commit status is a check, green when it says success and a refusal when it says failure"

fresh; pr_json "[$(lci SUCCESS)]"; out="$(op)"
[ "$(merges)" = 1 ] && ok "local-ci=success alone is green: the operator's road merges" || bad "green local-ci did not merge" "$out"
fresh; pr_json "[$(lci SUCCESS)]"
[ "$(watch_ci)" = green ] && ok "the watch reads local-ci=success as green" || bad "watch did not read green" "$(bash "$SEAL" watch 2>&1)"

fresh; pr_json "[$(lci FAILURE)]"; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "red gate" && printf '%s' "$out" | grep -q "local-ci=failure" \
  && ok "local-ci=failure is a refusal that names local-ci" || bad "red local-ci" "$out"
fresh; pr_json "[$(lci FAILURE)]"
[ "$(watch_ci)" = red ] && ok "the watch reads local-ci=failure as red" || bad "watch did not read red" "$(bash "$SEAL" watch 2>&1)"

fresh; pr_json "[$(lci ERROR)]"; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "local-ci=error" && ok "local-ci=error is a refusal too" || bad "error local-ci" "$out"

fresh; pr_json "[$(lci PENDING)]"; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "pending gate" && ok "local-ci=pending never merges, and says pending" || bad "pending local-ci" "$out"

fresh; pr_json "[$(lci PENDING 2026-12-12T09:00:00Z),$(lci SUCCESS 2026-12-12T09:05:00Z)]"; out="$(op)"
[ "$(merges)" = 1 ] && ok "the pass's own older pending beside its newer success is green" || bad "pending+success" "$out"

fresh; pr_json "[$(lci SUCCESS),{\"__typename\":\"CheckRun\",\"name\":\"gitleaks\",\"status\":\"COMPLETED\",\"conclusion\":\"FAILURE\"}]"; out="$(op)"
[ "$(merges)" = 0 ] && ok "a green local-ci never hides another red check" || bad "local-ci hid a red check" "$out"

fresh; pr_json "[]"; out="$(op)"
[ "$(merges)" = 0 ] && printf '%s' "$out" | grep -q "no checks" && ok "no status at all is still 'no checks', never green" || bad "empty rollup" "$out"
fresh; pr_json "[]"
[ "$(watch_ci)" = red ] && ok "the watch reads an empty rollup as red, never green" || bad "watch on empty" "$(bash "$SEAL" watch 2>&1)"

printf 'pr-seal local-ci: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
