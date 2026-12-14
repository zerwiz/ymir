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

# 2026-12-14: a closed seat is not idle. seat-reap stamps .<id>.idle-since while a seat sits finished; the exit
# (and so `ymir_errand close`) must clear it on every shelf, or Eir's seatreap reports a seat already gone.
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$YMIR_HOME/state/.reaptest-idle.idle-since"
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$YMIR_HOME/state/.reaptest-idle.handoff-idle"
mkdir -p "$XDG_STATE_HOME/ymir/seats/reaptest-idle"
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$XDG_STATE_HOME/ymir/seats/reaptest-idle/.reaptest-idle.idle-since"
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$XDG_STATE_HOME/ymir/seats/reaptest-idle/.reaptest-idle.handoff-idle"
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$YMIR_HOME/state/.reaptest-other.idle-since"
printf '%s\n' "$(( $(date +%s) - 600 ))" >"$YMIR_HOME/state/.reaptest-other.handoff-idle"
"$CTL" exit reaptest-idle >/dev/null 2>&1
check "the exit clears the seat's idle-since marker in the home's state" test ! -e "$YMIR_HOME/state/.reaptest-idle.idle-since"
check "…and its handoff-idle look there" test ! -e "$YMIR_HOME/state/.reaptest-idle.handoff-idle"
check "…and on the seat's own shelf" test ! -e "$XDG_STATE_HOME/ymir/seats/reaptest-idle/.reaptest-idle.idle-since"
check "…and its handoff-idle look there" test ! -e "$XDG_STATE_HOME/ymir/seats/reaptest-idle/.reaptest-idle.handoff-idle"
check "…and leaves another seat's marker alone" test -e "$YMIR_HOME/state/.reaptest-other.idle-since"
check "…and its handoff-idle look too" test -e "$YMIR_HOME/state/.reaptest-other.handoff-idle"

# P-0179: the exit drops the errand from the governor's paused list BEFORE the pane closes, by the errand's worktree
# (the entry is named by the worker's cwd, not by the errand id). The herdr stub keeps the list as it was at the close.
export YMIR_CHILL_STATE="$T/chill.json"
printf '#!/bin/sh\n[ "$1 $2" = "pane close" ] && cp "%s" "%s"\nexit 0\n' "$YMIR_CHILL_STATE" "$T/at-close.json" >"$T/stub/herdr"
mkdir -p "$R/.yggdrasil/held/sub"; meta held
( cd "$R/.yggdrasil/held/sub" && exec sleep 300 ) & kid=$!
trap 'kill -KILL "$kid" 2>/dev/null; rm -rf "$T"' EXIT
sleep 0.2; kill -STOP "$kid"
printf '{"paused": [{"pid": %s, "name": "sub", "pids": [[%s, %s]]}]}' "$kid" "$kid" "$(sed 's/.*) //' "/proc/$kid/stat" | awk '{print $20}')" >"$YMIR_CHILL_STATE"
"$CTL" exit reaptest-held >/dev/null 2>&1; sleep 0.2
check "the exit drops the errand from the paused list before its pane closes" \
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["paused"] == []' "$T/at-close.json"
left="$(sed 's/.*) //' "/proc/$kid/stat" 2>/dev/null | cut -c1)"
check "…and kills what was stopped there" test "${left:-Z}" = Z

[ "$FAILS" = 0 ] && printf 'test_eindri_exit_worktree: all passed\n' || printf 'test_eindri_exit_worktree: %s failed\n' "$FAILS"
[ "$FAILS" = 0 ]
