#!/usr/bin/env bash
# test_review_projects.sh — plan 401, proven: Glitnir's review board reads its repositories from the
# operator's registry through `warden-policy.py projects`, and watches the right ones by default.
#
#   1. every registry row with a git{} block is listed once, with its project id and name;
#   2. a repository in the operator's own hand is watched; an upstream the house only tracks is not;
#   3. `watch: true` puts an organisation's repository on the board; `watch: false` takes his own off;
#   4. two rows for one repository are one entry; a row without git{} is not a repository;
#   5. no registry is exit 1 with an empty list — never a guessed default.
#
# Against a fenced home only. Exit 0 when every case passes.
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
POLICY="$ROOT/bin/forge/warden-policy.py"
PASS=0; FAIL=0
check() { if [ "$1" = "0" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL: %s\n' "$2"; fi; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/review-projects.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

home="$WORK/home"
mkdir -p "$home/hodd/identity"
cat >"$home/hodd/identity/projects.yaml" <<'YAML'
projects:
- id: mine
  name: Mine
  git: { owner: octo, repo: mine }
- id: quiet
  name: Quiet one
  watch: false
  git: { owner: octo, repo: quiet }
- id: org-work
  name: Org work
  watch: true
  git: { owner: some-org, repo: work }
- id: upstream
  name: Upstream
  git: { owner: elsewhere, repo: tool }
- id: mine-again
  name: Mine again
  git: { owner: Octo, repo: Mine }
- id: no-git
  name: Not a repository
YAML

q() {  # <jq-ish python expression over the parsed JSON>
  YMIR_HOME="$home" YMIR_OPERATOR_GITHUB=octo python3 -I "$POLICY" projects --json \
    | python3 -c "import json,sys; d=json.load(sys.stdin); p={r['repo']: r for r in d['projects']}; print($1)"
}

[ "$(q 'len(d["projects"])')" = 4 ]; check $? "four repositories (one duplicate folded, one row without git{} skipped)"
[ "$(q 'p["octo/mine"]["id"] + "|" + p["octo/mine"]["name"]')" = "mine|Mine" ]; check $? "the first row names the repository's project"
[ "$(q 'p["octo/mine"]["watch"]')" = True ]; check $? "his own repository is watched"
[ "$(q 'p["octo/quiet"]["watch"]')" = False ]; check $? "watch: false takes his own off the board"
[ "$(q 'p["some-org/work"]["watch"]')" = True ]; check $? "watch: true puts an organisation's repository on the board"
[ "$(q 'p["elsewhere/tool"]["watch"]')" = False ]; check $? "an upstream the house only tracks is not watched"
[ "$(q 'd["projects"][0]["watch"]')" = True ]; check $? "watched projects are listed first"

out="$(YMIR_HOME="$home" YMIR_OPERATOR_GITHUB=octo python3 -I "$POLICY" projects)"
case "$out" in *'projects[4]{id,name,repo,kept,watch}:'*) check 0 "" ;; *) check 1 "the table form names its columns" ;; esac

ghost="$WORK/ghost"; mkdir -p "$ghost/hodd/identity"
YMIR_HOME="$ghost" python3 -I "$POLICY" projects --json >"$WORK/ghost.json" 2>/dev/null
[ $? -eq 1 ]; check $? "no registry is exit 1"
[ "$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["projects"]))' "$WORK/ghost.json")" = 0 ]
check $? "no registry lists nothing — never a guessed default"

printf 'test_review_projects: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
