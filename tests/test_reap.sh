#!/usr/bin/env bash
# test_reap.sh — bin/forge/reap.sh on a throwaway repository: the dry run deletes nothing, --apply takes
# exactly what it said, and every refusal leaves the repository as it was.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REAP="$ROOT/bin/forge/reap.sh"
. "$ROOT/tests/reap_fixture.sh"
trap 'rm -rf "$T"' EXIT
make_repo
REC="$YMIR_HOME/hodd/data/retired-branches/$(date +%Y-%m-%d)-proj.md"

before="$(snapshot)"
out="$("$REAP" "$R" 2>&1)"; rc=$?
check "the default is a dry run and exits 0" test "$rc" = 0
check "the dry run deletes nothing" test "$before" = "$(snapshot)"
check "the dry run writes no record" test ! -e "$REC"
check "it counts" grep -q '^counts: repo=proj worktrees=3 local_branches=9 remote_branches=6' <<<"$out"
check "the dirty worktree is named" grep -q 'yggdrasil/dirty.*DIRTY' <<<"$out"

printf 'stray\n' >"$R/stray.txt"
refuse "--apply refuses a dirty main checkout" "$REAP" "$R" --apply
check "…and removes nothing" test "$before" = "$(snapshot)"
check "a dry run still answers there" "$REAP" "$R" --dry-run
rm "$R/stray.txt"

printf 'not a directory\n' >"$T/blocked"
refuse "--apply refuses when the record cannot be written" "$REAP" "$R" --apply --record "$T/blocked"
check "…and removes nothing at all" test "$before" = "$(snapshot)"

only_sha="$(git -C "$R" rev-parse only-here)"; ahead_sha="$(git -C "$R" rev-parse ahead)"
# a live process in a merged, clean worktree keeps it
git -C "$R" worktree add -q -b busy "$R/.yggdrasil/busy" main
( cd "$R/.yggdrasil/busy" && exec sleep 60 ) & BUSY=$!
out="$("$REAP" "$R" --apply 2>&1)"; rc=$?
kill "$BUSY" 2>/dev/null; wait "$BUSY" 2>/dev/null
check "--apply succeeds" test "$rc" = 0
check "the merged clean worktree is removed" test ! -e "$R/.yggdrasil/clean"
check "the dirty worktree stays, with its file" test -f "$R/.yggdrasil/dirty/unsaved.txt"
check "the unmerged worktree stays" test -d "$R/.yggdrasil/owed"
check "a worktree a process stands in stays" test -d "$R/.yggdrasil/busy"
check "…and so does its branch" has_branch busy
check "main stays" has_branch main
check "a checked-out branch stays" has_branch merged-dirty
check "the unmerged checked-out branch stays" has_branch owed
refuse "the merged branch of the removed worktree is deleted" has_branch merged-pushed
refuse "the duplicate of a pushed branch is deleted" has_branch dup
check "…and origin keeps it" on_origin dup
refuse "the local-only branch is deleted" has_branch only-here
refuse "the branch ahead of origin is deleted" has_branch ahead
refuse "the merged local-only branch is deleted" has_branch merged-local
check "the local-only branch is recorded with its commit" grep -q "only-here.*$only_sha" "$REC"
check "the unpushed commit of 'ahead' is recorded" grep -q "ahead.*$ahead_sha" "$REC"
check "the merged local-only branch is recorded" grep -q 'merged-local' "$REC"
check "the record states its limit" grep -q 'git gc --prune' "$REC"
check "the recorded branch can be brought back" git -C "$R" branch back "$only_sha"
refuse "the merged remote branch is deleted" on_origin remote-merged
refuse "the other merged remote branch is deleted" on_origin merged-pushed
check "an unmerged remote branch stays" on_origin ahead
check "origin/main stays" on_origin main
# plan 403 §6.3: a SQUASH merge keeps different SHAs and the same patch — ancestry alone calls it unlanded
refuse "a branch landed by squash is deleted too" has_branch squashed
check "…and its remote copy with it" test -z "$(on_origin squashed)"

# ── the base: plan 403 §6.1 — `--base`, a non-main default, and a refusal instead of a guess ──────
make_preview_repo
out="$("$REAP" "$R2" 2>&1)"; rc=$?
check "a repo whose default is not main is swept against its own origin/HEAD" test "$rc" = 0
check "…its merged branch is named for deletion" grep -q 'landed-preview.*delete' <<<"$out"
check "…and the unlanded one is kept" grep -q 'owed-preview.*record+delete' <<<"$out"
check "…never against main" test -z "$(git -C "$R2" rev-parse -q --verify origin/main)"
git -C "$R2" symbolic-ref --delete refs/remotes/origin/HEAD
refuse "with no origin/HEAD and no --base, the door refuses instead of guessing main" "$REAP" "$R2"
msg="$("$REAP" "$R2" 2>&1)"
check "…and the refusal names the door that sets it" grep -q 'remote set-head origin -a' <<<"$msg"
check "…with --base it answers" "$REAP" "$R2" --base preview --dry-run
refuse "a --base that cannot be read is refused" "$REAP" "$R2" --base no-such-branch
refuse "--base with no branch is a usage error" "$REAP" "$R2" --base

refuse "a path that is no repository is refused" "$REAP" "$T/userhome"
refuse "an unknown flag is refused" "$REAP" "$R" --yes

[ "$FAILS" = 0 ] && printf 'test_reap: all passed\n' || printf 'test_reap: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
