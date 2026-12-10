#!/usr/bin/env bash
# test_eindri_exit_worktree.sh — `eindri-control.sh exit <id>` removes a merged clean worktree, and keeps
# and names any other. herdr is a stub; the repository is a throwaway.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CTL="$ROOT/bin/agents/eindri-control.sh"
. "$ROOT/tests/reap_fixture.sh"
trap 'rm -rf "$T"' EXIT
make_repo
mkdir -p "$T/stub"
printf '#!/bin/sh\nexit 0\n' >"$T/stub/herdr"; chmod +x "$T/stub/herdr"
PATH="$T/stub:$PATH"
meta() { printf 'worktree=%s\n' "$R/.yggdrasil/$1" >"$YMIR_HOME/state/reaptest-$1.meta"; }
for w in clean dirty owed; do meta "$w"; done

out="$("$CTL" exit reaptest-clean 2>&1)"
check "a merged clean worktree is removed with the seat" test ! -e "$R/.yggdrasil/clean"
check "…and the exit line says so" grep -q 'worktree removed (merged-pushed' <<<"$out"
check "…while the branch stays" has_branch merged-pushed

out="$("$CTL" exit reaptest-dirty 2>&1)"
check "a dirty worktree is kept" test -f "$R/.yggdrasil/dirty/unsaved.txt"
check "…and named" grep -q 'worktree KEPT: merged-dirty @ [0-9a-f]* — 1 uncommitted' <<<"$out"

sha="$(git -C "$R" rev-parse --short owed)"
out="$("$CTL" exit reaptest-owed 2>&1)"
check "an unmerged worktree is kept" test -d "$R/.yggdrasil/owed"
check "…with its branch and commit in the exit line" grep -q "worktree KEPT: owed @ $sha — not merged into origin/main" <<<"$out"

# plan 403 §6.3/§4.4: a SQUASH merge keeps different SHAs and the same patch. Ancestry alone would keep
# this worktree for ever; the shared patch-identity test is what lets the seat take it with it.
git -C "$R" worktree add -q "$R/.yggdrasil/squashed" squashed
meta squashed
refuse "the squashed branch is NOT an ancestor of main (the case has teeth)" git -C "$R" merge-base --is-ancestor squashed refs/remotes/origin/main
out="$("$CTL" exit reaptest-squashed 2>&1)"
check "a worktree landed by squash is removed with the seat" test ! -e "$R/.yggdrasil/squashed"
check "…and the exit line says so" grep -q 'worktree removed (squashed' <<<"$out"

out="$("$CTL" exit reaptest-nothing 2>&1)"; rc=$?
check "a seat with no worktree still exits 0" test "$rc" = 0

[ "$FAILS" = 0 ] && printf 'test_eindri_exit_worktree: all passed\n' || printf 'test_eindri_exit_worktree: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
