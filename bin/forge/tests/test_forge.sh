#!/usr/bin/env bash
# test_forge.sh — the PR road against a second forge: routing by remote, gh's words answered by a stub
# Forgejo, the merge doors on it, GitHub untouched, the smith's refusals kept.
# needs: git, jq, python3 with yaml. No network: the stub listens on loopback.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
T="$(mktemp -d)"
STUB=""
trap '[ -n "$STUB" ] && kill "$STUB" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
no() { fail=$((fail+1)); printf 'FAIL %s — %s\n' "$1" "${2-}"; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "want <$3> got <$2>"; fi; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) no "$1" "no <$3> in <$2>" ;; esac; }

python3 "$HERE/forge_stub.py" "$T/writes" >"$T/port" & STUB=$!
for _ in $(seq 50); do [ -s "$T/port" ] && break; python3 -c 'import time; time.sleep(0.1)'; done
PORT="$(cat "$T/port")"

mkdir -p "$T/home/config" "$T/home/hodd/secrets" "$T/fake"
printf 'FORGE_TOKEN=stub-token\n' >"$T/home/hodd/secrets/forge.env"
cat >"$T/home/config/forges.yaml" <<YAML
forges:
  - host: forge.invalid
    api: http://127.0.0.1:$PORT/api/v1
    login: boss
    token_file: hodd/secrets/forge.env
    token_key: FORGE_TOKEN
    repos: [acme/app]
YAML
printf '#!/usr/bin/env bash\necho "GITHUB $*"\n' >"$T/fake/gh"; chmod +x "$T/fake/gh"
git init -q "$T/forge-clone"; git -C "$T/forge-clone" remote add origin https://forge.invalid/acme/app.git
git init -q "$T/hub-clone"; git -C "$T/hub-clone" remote add origin https://github.com/acme/app.git
git init -q "$T/other"; git -C "$T/other" remote add origin git@github.com:someone/thing.git

BASE_PATH="$PATH"
export YMIR_HOME="$T/home" PATH="$T/fake:$BASE_PATH" YMIR_STATE_DIR="$T/state"
unset YMIR_FORGES_FILE YMIR_FORGE_TOKEN YMIR_FORGE_REPO YMIR_SMITH YMIR_SMITH_PR GH_REPO
# shellcheck source=bin/forge/forge-lib.sh
. "$ROOT/bin/forge/forge-lib.sh"

cd "$T/other" || exit 1
is "a GitHub repository goes to gh" "$(gh pr list -R someone/thing)" "GITHUB pr list -R someone/thing"
is "a claimed repository named by slug goes to the forge" "$(gh pr view 1 -R acme/app --json headRefName -q .headRefName)" "eindri/one"
cd "$T/hub-clone" || exit 1
is "a clone whose origin is still GitHub stays on GitHub" "$(gh pr view 1)" "GITHUB pr view 1"
cd "$T/forge-clone" || exit 1
is "a forge clone needs no -R" "$(gh pr view 1 --json number -q .number)" "1"
is "a full GitHub URL stays on GitHub" "$(gh pr view https://github.com/x/y/pull/4)" "GITHUB pr view https://github.com/x/y/pull/4"
is "checks: the newest status per context" "$(gh pr view 1 --json statusCheckRollup -q '.statusCheckRollup[] | .context + "=" + .state')" "ci=SUCCESS"
is "mergeable is gh's shape" "$(gh pr view 1 --json mergeable,mergeStateStatus -q '.mergeable + "/" + .mergeStateStatus')" "MERGEABLE/CLEAN"
has "pr checks passes" "$(gh pr checks https://forge.invalid/acme/app/pulls/1)" "pass"
is "comments carry the author" "$(gh pr view 1 --json comments -q '.comments[] | [.author.login, .body] | @tsv')" "$(printf 'judge\tAPPROVE')"
has "a verdict comment lands" "$(gh pr comment 1 -R acme/app --body 'NEEDS-REWORK')" "issuecomment-9"
has "a pull request opens" "$(gh pr create --title t --body b --head eindri/three)" "/acme/app/pulls/3"
is "api user is the forge's login" "$(gh api user --jq .login)" "boss"
is "viewer permission" "$(gh repo view acme/app --json viewerPermission -q .viewerPermission)" "WRITE"
is "the operator's login on this repository" "$(python3 "$ROOT/bin/forge/warden-policy.py" operator-logins acme/app)" "boss"
gh pr view 1 --json nonsense >/dev/null 2>&1; is "an unknown field is refused, never guessed" "$?" "1"
gh issue list >/dev/null 2>&1; is "an unanswered word is refused" "$?" "2"

# the merge doors: method, the stacked PR moved first, the head pinned, a written message
is "merge method" "$(bash "$ROOT/bin/forge/merge-method.sh" 1 acme/app)" "--squash"
is "pr-body reads by URL" "$(bash "$ROOT/bin/forge/pr-body.sh" get https://forge.invalid/acme/app/pulls/1)" "what it does"
del="$(. "$ROOT/bin/forge/merge-method.sh"; delete_branch_flag 1 acme/app 2>/dev/null)"
is "the branch may be deleted once the stack is moved" "$del" "--delete-branch"
has "the stacked PR was retargeted" "$(cat "$T/writes")" 'PATCH /api/v1/repos/acme/app/pulls/2 {"base": "main"}'

# a smith is refused on this forge too, and reaches the forge through the shim when it may act
export YMIR_SMITH=w1
export PATH="$ROOT/bin/forge/smith-bin:$T/fake:$BASE_PATH"
# shellcheck source=bin/forge/forge-lib.sh
. "$ROOT/bin/forge/forge-lib.sh"
out="$(gh pr merge 1 --squash 2>&1)"; rc=$?
is "a smith cannot merge on the forge" "$rc" "1"
has "and is told the road" "$out" "reviewer"
is "a smith reads the forge through the shim" "$(gh pr view 2 --json number -q .number)" "2"
is "a smith's GitHub call still reaches gh" "$(cd "$T/other" && gh pr view 7)" "GITHUB pr view 7"
unset YMIR_SMITH

export PATH="$T/fake:$BASE_PATH"
# shellcheck source=bin/forge/forge-lib.sh
. "$ROOT/bin/forge/forge-lib.sh"
gh pr merge 1 -R acme/app --squash --delete-branch --match-head-commit "$(printf 'a%.0s' $(seq 40))" >/dev/null 2>&1
is "merge" "$?" "0"
has "the merge writes its own message" "$(grep /pulls/1/merge "$T/writes")" '"Do": "squash", "MergeMessageField": "feat: eindri/one"'
has "the merge pins the head" "$(grep /pulls/1/merge "$T/writes")" '"head_commit_id"'
is "the merge commit reads back" "$(gh pr view 1 --json mergeCommit -q .mergeCommit.oid)" "$(printf 'c%.0s' $(seq 40))"

has "git gets the token by path" "$(printf 'protocol=https\nhost=forge.invalid\n' | python3 "$ROOT/bin/forge/forge.py" credential get)" "password=stub-token"
is "no token for another host" "$(printf 'protocol=https\nhost=github.com\n' | python3 "$ROOT/bin/forge/forge.py" credential get)" ""

rm "$T/home/hodd/secrets/forge.env"
out="$(gh pr view 1 2>&1)"; has "no token yet is said plainly" "$out" "the token for forge.invalid is not there yet"
printf 'forges: [\n' >"$T/home/config/forges.yaml"
gh pr view 1 >/dev/null 2>&1; is "a broken forges file refuses, never falls back to GitHub" "$?" "1"
rm "$T/home/config/forges.yaml"
is "no forges file: gh as before" "$(gh pr view 1)" "GITHUB pr view 1"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
