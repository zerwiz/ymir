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
check "it counts" grep -q '^counts: repo=proj worktrees=6 local_branches=12 remote_branches=7' <<<"$out"
check "the dirty worktree is named" grep -q 'yggdrasil/dirty.*DIRTY' <<<"$out"
# plan 403 §6.2: a worktree outside .yggdrasil is found by git, not by a folder name; a locked one and a
# detached one are a person's word and no branch to judge, so --apply keeps both, with their branches.
check "the worktree outside .yggdrasil is listed for removal" grep -q 'elsewhere.*remove' <<<"$out"
check "a locked worktree is shown as keep" grep -q 'yggdrasil/locked.*keep.*locked' <<<"$out"
check "a detached worktree is shown as keep" grep -q 'yggdrasil/detached.*keep.*detached HEAD' <<<"$out"
# plan 403 §6.4: a long-lived branch at the base's tip is merged by every test — and still not ours to delete
check "a long-lived branch at the base's tip is shown as keep" grep -q '"develop".*keep.*long-lived' <<<"$out"
check "…on both sweeps" test "$(grep -c '.develop.,.*keep.*long-lived' <<<"$out")" = 2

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
check "a worktree outside .yggdrasil is removed" test ! -e "$T/elsewhere"
check "a locked worktree stays" test -d "$R/.yggdrasil/locked"
check "…and so does its merged branch" has_branch locked-merged
check "a detached worktree stays" test -d "$R/.yggdrasil/detached"
check "a long-lived branch survives --apply here" has_branch develop
check "…and on origin" on_origin develop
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

# ── the keep list: plan 403 §6.4 — a long-lived branch is never swept ────────────────────────────
# A branch at the base's own tip is "merged" by ancestry and by patch; a long-lived one must still live.
git -C "$R" branch long-lived main; git -C "$R" branch house-win main; git -C "$R" branch never-touched main
git -C "$R" push -q origin long-lived house-win never-touched
mkdir -p "$YMIR_HOME/config"
printf '# <repo name|*> <branch|glob>\nproj house-*\nother-repo never-touched\n' >"$YMIR_HOME/config/reap-keep.txt"
out="$("$REAP" "$R" --keep long-lived 2>&1)"; rc=$?
check "--keep and the home's list are read" test "$rc" = 0
check "a --keep branch is shown as keep" grep -q '"long-lived".*keep.*long-lived' <<<"$out"
check "a branch the home's list names for this repo is shown as keep" grep -q '"house-win".*keep.*long-lived' <<<"$out"
out="$("$REAP" "$R" --apply --keep long-lived 2>&1)"; rc=$?
check "--apply succeeds with a keep list" test "$rc" = 0
check "the --keep branch survives --apply" on_origin long-lived
check "…and its local copy survives too" has_branch long-lived
check "a branch the home's keep list names survives" on_origin house-win
check "…and its local copy too" has_branch house-win
refuse "a branch kept only for another repository is still swept" on_origin never-touched
printf 'half-a-line\n' >"$YMIR_HOME/config/reap-keep.txt"
out="$("$REAP" "$R" 2>&1)"
check "a keep line that is not '<repo|*> <pattern>' is named, not guessed" grep -q 'reap-keep.txt line 1 is not' <<<"$out"
check "…and the run still answers" test -n "$out"
rm -f "$YMIR_HOME/config/reap-keep.txt"

# ── the base: plan 403 §6.1 — `--base`, a non-main default, and a refusal instead of a guess ──────
make_preview_repo
out="$("$REAP" "$R2" 2>&1)"; rc=$?
check "a repo whose default is not main is swept against its own origin/HEAD" test "$rc" = 0
check "…its merged branch is named for deletion" grep -q 'landed-preview.*delete' <<<"$out"
check "…and the unlanded one is kept" grep -q 'owed-preview.*record+delete' <<<"$out"
check "…never against main" test -z "$(git -C "$R2" rev-parse -q --verify origin/main)"
# git 2.48+ writes a missing origin/HEAD back on every fetch, and the door fetches before it reads the
# base. So the refusal below stands only while the DOOR holds that off itself
# (`git -c remote.origin.followRemoteHEAD=never fetch`, bin/forge/reap.sh). Nothing here sets that
# config: the repository keeps git's own default, and the last assertion fails if the door's fetch
# writes origin/HEAD back — which is exactly what happens on git >= 2.48 without the door's flag.
git -C "$R2" symbolic-ref --delete refs/remotes/origin/HEAD
refuse "with no origin/HEAD and no --base, the door refuses instead of guessing main" "$REAP" "$R2"
refuse "…and the door's own fetch did not write origin/HEAD back" git -C "$R2" symbolic-ref -q refs/remotes/origin/HEAD
msg="$("$REAP" "$R2" 2>&1)"
check "…and the refusal names the door that sets it" grep -q 'remote set-head origin -a' <<<"$msg"
check "…with --base it answers" "$REAP" "$R2" --base preview --dry-run
refuse "a --base that cannot be read is refused" "$REAP" "$R2" --base no-such-branch
refuse "--base with no branch is a usage error" "$REAP" "$R2" --base

refuse "a path that is no repository is refused" "$REAP" "$T/userhome"
refuse "an unknown flag is refused" "$REAP" "$R" --yes
refuse "--keep with no branch is a usage error" "$REAP" "$R" --keep

[ "$FAILS" = 0 ] && printf 'test_reap: all passed\n' || printf 'test_reap: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
