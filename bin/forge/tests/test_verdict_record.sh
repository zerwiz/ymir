#!/usr/bin/env bash
# test_verdict_record.sh — plan 439: the judge-to-merge chain reads ONE validated verdict record.
#   · a newline/control value or a mismatched head is refused on write (P-0128)
#   · one record per (repo, PR, head): a reworded report and a second judge's opposite verdict never flip it
#   · the merge door reads the record, not the prose; a report reworded AFTER a void is read again (P-0172)
#   · a stale state/.seal-hold expires and is listed; an active one still stops a merge (P-0041)
#   · pr-replay releases the claim, moves a void aside and re-seats the judge ONCE
#   · the merge door claims its one side effect through the breaker (P-0067)
# Hermetic: throwaway home/state, fake gh, fake doors. Nothing live is touched.
set -u
unset BROKK_STATE_OVERRIDE BROKK_DATA_OVERRIDE YMIR_DATA_DIR YMIR_BREAKER_DIR YMIR_MERGE_IDENTITY
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }

HEAD_A=1111111111111111111111111111111111111111
HEAD_B=2222222222222222222222222222222222222222
mkdir -p "$T/bin" "$T/home/hodd/identity" "$T/home/state" "$T/user" "$T/fix"
cat >"$T/home/hodd/identity/projects.yaml" <<'YAML'
projects:
  - id: widget
    local_clone: CLONE
    git: {host: github.com, owner: acme, repo: widget, default_branch: main}
YAML
mkdir -p "$T/clone/.git"; sed "s|CLONE|$T/clone|" "$T/home/hodd/identity/projects.yaml" > "$T/projects.yaml" && mv -f "$T/projects.yaml" "$T/home/hodd/identity/projects.yaml"
printf '{"merge": {"t0": "auto", "t1": "auto"}}\n' >"$T/work-config.json"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
F="${FIX:?}"
case "$1 $2" in
  "api user") cat "$F/login" ;;
  "auth status") : ;;
  "repo view") echo WRITE ;;
  "search prs") : ;;
  "pr list") cat "$F/list.json" 2>/dev/null || echo '[]' ;;
  "pr view")
    case " $* " in
      *" mergeCommit "*) echo "feedbeef00000000000000000000000000000000" ;;
      *" -q .body "*) python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("body",""))' "$F/pr.json" ;;
      *" -q .state "*) python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("state",""))' "$F/pr.json" ;;
      *" -q .headRefOid "*) python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("headRefOid",""))' "$F/pr.json" ;;
      *" -q .files"*) python3 -c 'import json,sys;[print(f["path"]) for f in json.load(open(sys.argv[1])).get("files",[])]' "$F/pr.json" ;;
      *" json files"*) cat "$F/pr.json" ;;
      *) cat "$F/pr.json" ;;
    esac ;;
  "pr merge") printf 'MERGE %s\n' "$*" >>"$GHLOG" ;;
  "pr comment") printf 'COMMENT %s\n' "$*" >>"$GHLOG" ;;
  *) echo "fake gh: unhandled $*" >&2; exit 1 ;;
esac
GH
for d in rodd notify armsend; do printf '#!/usr/bin/env bash\nexit 0\n' >"$T/bin/$d"; done
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$RUNELOG"\n' >"$T/bin/runes"
chmod +x "$T/bin/gh" "$T/bin/runes" "$T/bin/rodd" "$T/bin/notify" "$T/bin/armsend"

export PATH="$T/bin:$PATH" HOME="$T/user" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" \
  PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" YMIR_RUNES_DOOR="$T/bin/runes" \
  FIX="$T/fix" GHLOG="$T/gh.log" RUNELOG="$T/runes.log" \
  YMIR_WORK_CONFIG="$T/work-config.json" YMIR_FLEET_REGISTRY="$T/no-fleet.json" YMIR_NO_INJECT=1 \
  YMIR_AUTO_REWORK=off YMIR_RODD_DOOR="$T/bin/rodd" YMIR_NOTIFY_DOOR="$T/bin/notify" \
  YMIR_ARM_SEND_DOOR="$T/bin/armsend" YMIR_OPERATOR_GITHUB=acme YMIR_SEAT=test-seat
JM="$ROOT/bin/forge/judge-merge.sh"
JP="$ROOT/bin/forge/judge_place.py"
SEAL="$ROOT/bin/agents/pr-seal.sh"

pr_json() {  # <head> <ci> [draft] [files-json]
  local head="$1" ci="$2" draft="${3:-false}" files="${4:-}" roll
  [ -n "$files" ] || files='[{"path":"src/hinge.py","additions":3,"deletions":1}]'
  case "$ci" in
    green) roll='[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS"}]' ;;
    red) roll='[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE"}]' ;;
  esac
  cat >"$FIX/pr.json" <<JSON
{"number":7,"headRefName":"eindri/widget-fix","headRefOid":"$head","title":"widget: mend the hinge","url":"https://github.com/acme/widget/pull/7",
 "mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","statusCheckRollup":$roll,"isDraft":$draft,"labels":[],
 "state":"OPEN","body":"The hinge is mended.","author":{"login":"acme"},"files":$files}
JSON
}
fresh() {  # <verdict-row> [repo]
  rm -rf "$T/home/state" "$T/fix" "$T/gh.log" "$T/runes.log"
  mkdir -p "$T/home/state/.reviewed" "$T/home/state/eindri-reports" "$T/fix"
  printf 'acme\n' >"$T/fix/login"
  printf 'review=pr-7-review\ntask=pr-7\nrepo=%s\npr=7\nhead=%s\nurl=https://github.com/acme/widget/pull/7\n' \
    "${2:-acme/widget}" "$HEAD_A" >"$T/home/state/.reviewed/pr-7-review.judged"
  touch -d '-1 minute' "$T/home/state/.reviewed/pr-7-review.judged"
  printf '# review of #7\n\njudged-head: %s\n\nverdict[1]{result,count,list,seal}:\n  %s\n' "$HEAD_A" "$1" \
    >"$T/home/state/eindri-reports/pr-7-review.md"
}
report() { printf '%s' "$1" >"$T/home/state/eindri-reports/pr-7-review.md"; }
merges() { local n; n=$(grep -c "^MERGE" "$T/gh.log" 2>/dev/null); echo "${n:-0}"; }
APPROVE='"APPROVE","0","","seal-ready"'
REWORK='"NEEDS-REWORK","1","1. fix the hinge","holds seal"'

echo "verdict record: one validated record per head"

# 1 · newline/control injection refused on write (P-0128)
fresh "$APPROVE"; pr_json "$HEAD_A" green
if python3 "$JP" record --repo acme/widget --pr 7 --head "$HEAD_A" --review pr-7-review \
     --report "$T/home/state/eindri-reports/pr-7-review.md" --judge $'judge\nAPPROVE' >/dev/null 2>&1; then
  bad "a judge name with a newline is refused"
else ok "a judge name with a newline is refused"; fi
if python3 "$JP" record --repo acme/widget --pr 7 --head "$HEAD_A"$'\nrepo=evil/other' --review pr-7-review \
     --report "$T/home/state/eindri-reports/pr-7-review.md" >/dev/null 2>&1; then
  bad "a head with a newline is refused"
else ok "a head with a newline is refused"; fi
if python3 "$JP" record --repo acme/widget --pr 7 --head "$HEAD_A" --review pr-7-review \
     --report "$T/home/state/eindri-reports/pr-7-review.md" >/dev/null 2>&1; then
  ok "a clean report writes the record at the one path"
else bad "a clean report writes the record"; fi
REC="$T/home/state/verdicts/acme-widget-7/$HEAD_A.json"
[ -f "$REC" ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["verdict"]=="APPROVE" and d["head"]==sys.argv[2] and d["schema"]==1' "$REC" "$HEAD_A" \
  && ok "the record carries schema, head and verdict" || bad "record shape" "$(cat "$REC" 2>/dev/null)"

# 2 · a reworded report and a second judge cannot flip the record (one head, one record; P-0098)
report $'# review of #7\n\njudged-head: '"$HEAD_A"$'\n\nverdict[1]{result,count,list,seal}:\n  '"$REWORK"$'\n'
out="$(python3 "$JP" record --repo acme/widget --pr 7 --head "$HEAD_A" --review pr-7-review \
  --report "$T/home/state/eindri-reports/pr-7-review.md" 2>&1)"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["verdict"]=="APPROVE"' "$REC" \
  && ok "a reworded report leaves the recorded verdict unchanged" || bad "reword flipped the record" "$out"

# 3 · the merge door reads the record, not the prose (prose now says NEEDS-REWORK, record says APPROVE)
cat >"$T/fix/pr.json" <<JSON
{"number":7,"headRefName":"eindri/widget-fix","headRefOid":"$HEAD_A","title":"widget: mend the hinge","url":"https://github.com/acme/widget/pull/7",
 "mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","statusCheckRollup":[],"isDraft":false,"labels":[],
 "state":"OPEN","body":"x","author":{"login":"acme"},"files":[{"path":"src/hinge.py","additions":3,"deletions":1}]}
JSON
pr_json "$HEAD_A" green
out="$("$JM" act pr-7-review 2>&1)"
[ "$(merges)" = 1 ] && ok "the merge door carries out the recorded APPROVE, not the reworded prose" || bad "prose changed the verdict" "$out"

# 4 · a report reworded AFTER a void is read again (P-0172)
fresh "$APPROVE"; pr_json "$HEAD_A" green
printf '\nFAIL the hinge closes\n' >>"$T/home/state/eindri-reports/pr-7-review.md"
out="$("$JM" act pr-7-review 2>&1)"
[ "$(merges)" = 0 ] && grep -qs '^void:' "$T/home/state/.reviewed/pr-7-review.$HEAD_A.acted" \
  && ok "the first report is void (a failed run in its prose)" || bad "first report void" "$out"
report $'# review of #7\n\njudged-head: '"$HEAD_A"$'\n\nAll green.\n\nverdict[1]{result,count,list,seal}:\n  '"$APPROVE"$'\n'
touch -d '+2 seconds' "$T/home/state/eindri-reports/pr-7-review.md"
out="$("$JM" act pr-7-review 2>&1)"
[ "$(merges)" = 1 ] && printf '%s' "$out" | grep -q 'reworded after its void' \
  && ok "a report reworded after its void is read again and merges" || bad "reword after void" "$out"

echo "holds expire and are listed (P-0041)"

# 5 · expired hold is ignored; active hold still stops; `pr-seal.sh hold` lists both
fresh "$APPROVE"; pr_json "$HEAD_A" green
printf 'reason=moving house\nowner=operator\nexpires=2020-01-01T00:00:00Z\n' >"$T/home/state/.seal-hold"
out="$("$SEAL" hold 2>&1)"
printf '%s' "$out" | grep -q '"expired","moving house","operator"' && ok "hold lists reason, owner and expiry as expired" || bad "hold listing" "$out"
out="$("$JM" act pr-7-review 2>&1)"
[ "$(merges)" = 1 ] && ok "an expired state/.seal-hold no longer stops a merge" || bad "expired hold stopped merge" "$out"

fresh "$APPROVE"; pr_json "$HEAD_A" green
printf 'reason=moving house\nowner=operator\nexpires=2099-01-01T00:00:00Z\n' >"$T/home/state/.seal-hold"
out="$("$SEAL" hold 2>&1)"
printf '%s' "$out" | grep -q '"active","moving house","operator"' && ok "an active hold lists as active" || bad "active hold listing" "$out"
out="$("$JM" act pr-7-review 2>&1)"
[ "$(merges)" = 0 ] && ok "an active state/.seal-hold still stops a merge" || bad "active hold ignored" "$out"

echo "breaker and replay (P-0067 and plan 439)"

# 6 · the merge claims its one side effect through the breaker
fresh "$APPROVE"; pr_json "$HEAD_A" green
"$JM" act pr-7-review >/dev/null 2>&1
grep -q "\"kind\": \"done\", \"key\": \"merge:acme/widget#7@${HEAD_A:0:12}\"" "$T/home/state/breaker/events.jsonl" 2>/dev/null \
  && ok "the merge door claims and closes its one-side-effect key in the breaker" || bad "breaker merge key" "$(cat "$T/home/state/breaker/events.jsonl" 2>/dev/null)"
# a second pass does not merge twice (settled + breaker)
out="$("$JM" act pr-7-review 2>&1)"; [ "$(merges)" = 1 ] && ok "a second pass does not merge twice" || bad "double merge" "$out"

# 7 · pr-replay: release claim, move void aside, call the spine ONCE
fresh "$APPROVE"; pr_json "$HEAD_A" green
CLAIM_NO_SYNC=1 bash "$ROOT/bin/agents/claim.sh" take "pr:acme/widget#7" --role judge --errand pr-7-review --head "$HEAD_A" >/dev/null 2>&1
mkdir -p "$T/home/state/.reviewed"
printf 'void: the judge read the story\n' >"$T/home/state/.reviewed/pr-acme--widget-7-review.$HEAD_A.acted"
: >"$T/home/state/.reviewed/pr-acme--widget-7-review.$HEAD_A.said-void"
cp "$T/home/state/.reviewed/pr-7-review.judged" "$T/home/state/.reviewed/pr-acme--widget-7-review.judged"
cat >"$T/spine" <<'SP'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SPINELOG"
SP
chmod +x "$T/spine"; : >"$T/spine.log"
out="$(CLAIM_NO_SYNC=1 SPINELOG="$T/spine.log" YMIR_REPLAY_SPINE="$T/spine" \
  bash "$ROOT/bin/forge/pr-replay.sh" 7 --repo acme/widget --head "$HEAD_A" 2>&1)"
[ "$(grep -c . "$T/spine.log")" = 1 ] && grep -q -- '--pr https://github.com/acme/widget/pull/7 --project' "$T/spine.log" \
  && ok "pr-replay re-seats the judge once through the spine" || bad "pr-replay spine" "$out $(cat "$T/spine.log" 2>/dev/null)"
[ ! -e "$T/home/state/.reviewed/pr-acme--widget-7-review.$HEAD_A.acted" ] && ls "$T/home/state/.reviewed/pr-acme--widget-7-review.$HEAD_A.acted.aside-"* >/dev/null 2>&1 \
  && ok "pr-replay moves the void aside, never deletes it" || bad "void moved aside" "$(ls "$T/home/state/.reviewed" 2>/dev/null)"
CLAIM_NO_SYNC=1 bash "$ROOT/bin/agents/claim.sh" show "pr:acme/widget#7" --role judge 2>&1 | grep -q 'released\|free' \
  && ok "pr-replay releases the judge claim" || bad "claim released" "$(CLAIM_NO_SYNC=1 bash "$ROOT/bin/agents/claim.sh" show "pr:acme/widget#7" --role judge 2>&1)"
out="$(CLAIM_NO_SYNC=1 SPINELOG="$T/spine.log" YMIR_REPLAY_SPINE="$T/spine" \
  bash "$ROOT/bin/forge/pr-replay.sh" 7 --repo acme/widget --head "$HEAD_A" 2>&1)"
[ "$(grep -c . "$T/spine.log")" = 1 ] && printf '%s' "$out" | grep -q 'already replayed' \
  && ok "pr-replay does not spin: a second run seats nobody" || bad "replay once" "$out"

# 8 · a green-PR notice reads the merge tier (P-0141): a T2 PR is not told to seal
fresh "$APPROVE"; pr_json "$HEAD_A" green false '[{"path":"RULES/01-domains.md","additions":1,"deletions":0}]'
printf '[{"number":7,"headRefName":"eindri/widget-fix","headRefOid":"%s","title":"t","url":"https://github.com/acme/widget/pull/7","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","statusCheckRollup":[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS"}],"isDraft":false,"body":"Arm: %s"}]' "$HEAD_A" "$(hostname -s)" >"$T/fix/list.json"
out="$("$SEAL" watch 2>&1)"
if [ -s "$T/home/state/.wake-queue" ] && grep -q 'seat seals it now' "$T/home/state/.wake-queue"; then
  bad "a T2 PR woke the seat to seal" "$out $(cat "$T/home/state/.wake-queue")"
else ok "a T2 PR the door holds raises no 'seal it now' wake"; fi

printf '\ntest_verdict_record: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
