#!/usr/bin/env bash
# test_eindri_role.sh — a brief that asks for work is never guessed onto the read-only judge (register P-0008).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
pass=0; fail=0
role() { bash "$ROOT/bin/agents/eindri-role.sh" choose "$1" 2>/dev/null | sed -n 's/^  "\([^"]*\)".*/\1/p'; }
is()   { local got; got="$(role "$2")"; if [ "$got" $1 forseti ]; then pass=$((pass+1)); else fail=$((fail+1)); printf 'FAIL: "%s" -> %s\n' "$2" "$got"; fi; }
is != "finish the open PR for queue row 1 and open the pull request"
is != "task: finish queue row 1, commit and push, then open a PR for review"
is != "rework the pull request the judge refused"
is =  "review the PR 12"
is =  "judge the queue"
is =  "review the pr and say whether it may be pushed"
printf 'eindri-role: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
