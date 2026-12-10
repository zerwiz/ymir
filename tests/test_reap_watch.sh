#!/usr/bin/env bash
# test_reap_watch.sh — the clock row: silent under the limits, ONE wake over them, and it never deletes.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOB="$ROOT/bin/time/nornir-job-reap-watch.sh"
. "$ROOT/tests/reap_fixture.sh"
trap 'rm -rf "$T"' EXIT
make_repo
mkdir -p "$YMIR_HOME/config"
printf '# watched\n%s\n%s\n' "$R" "$R" >"$YMIR_HOME/config/reap-repos.txt"
Q="$YMIR_HOME/state/.wake-queue"
before="$(snapshot)"

check "under the limits it exits 0" "$JOB"
check "…and wakes nobody" test ! -s "$Q"

YMIR_REAP_MAX_WORKTREES=2 "$JOB" >/dev/null 2>&1; rc=$?
check "over the worktree limit it exits 3" test "$rc" = 3
check "two repositories over raise one wake" test "$(grep -c . "$Q" 2>/dev/null)" = 1
check "the wake names the repo, the count and the command" grep -q "$R has 6 worktrees.*reap.sh $R --dry-run" "$Q"

rm -f "$Q"
YMIR_REAP_MAX_BRANCHES=7 "$JOB" >/dev/null 2>&1; rc=$?
check "over the branch limit it exits 3" test "$rc" = 3
check "it never deletes" test "$before" = "$(snapshot)"

rm -f "$Q"
printf '%s\n' "$T/no-such-repo" >"$YMIR_HOME/config/reap-repos.txt"
refuse "a repository it cannot read is a failure, not a green" "$JOB"

[ "$FAILS" = 0 ] && printf 'test_reap_watch: all passed\n' || printf 'test_reap_watch: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
