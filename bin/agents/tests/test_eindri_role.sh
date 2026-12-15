#!/usr/bin/env bash
# test_eindri_role.sh — a brief that asks for work is never guessed onto the read-only judge (register P-0008, plan 441).
# The plan asks for a table of 20 briefs: verbs finish / open the PR / commit force a writer role; a brief that
# opens by asking for a judgement stays the judge's.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
pass=0; fail=0
role() { bash "$ROOT/bin/agents/eindri-role.sh" choose "$1" 2>/dev/null | sed -n 's/^  "\([^"]*\)".*/\1/p'; }
is() { local got; got="$(role "$2")"; if [ "$got" $1 forseti ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL: %s (want %s): "%s" -> %s\n' "$3" "$1" "$2" "$got"; fi; }
N=0; c() { N=$((N+1)); is "$1" "$2" "#$N"; }
c != "finish the open PR for queue row 1 and open the pull request"
c != "task: finish queue row 1, commit and push, then open a PR for review"
c != "rework the pull request the judge refused"
c != "commit the fix and open the PR"
c != "finish the migration and commit it"
c != "implement the cache and commit"
c != "open the PR for the branch"
c != "open a pull request for this fix"
c != "write the tests and commit"
c != "finish the plan and open the PR"
c != "commit the parser change"
c != "finish the release note"
c != "open the pull request for the gate fix"
c != "commit the documentation and open the PR"
c =  "review the PR 12"
c =  "judge the queue"
c =  "review the pr and say whether it may be pushed"
c =  "review the pull request"
c =  "audit the security model"
c =  "verify the release before it ships"
printf 'eindri-role: %s passed, %s failed (20 briefs)\n' "$pass" "$fail"
[ "$fail" = 0 ]
