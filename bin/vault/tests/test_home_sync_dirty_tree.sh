#!/usr/bin/env bash
# test_home_sync_dirty_tree.sh — another seat's dirty file never stops a seat editing the home, and is
# never committed, stashed or overwritten for it.
#
#   bash bin/vault/tests/test_home_sync_dirty_tree.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/vault/home-sync.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }

who() { git -C "$1" config user.name tester; git -C "$1" config user.email tester@example.org; git -C "$1" config commit.gpgsign false; }
git init -q --bare -b main "$T/remote.git"
git clone -q "$T/remote.git" "$T/other" 2>/dev/null; who "$T/other"
mkdir -p "$T/other/hodd"
for f in theirs staged mine; do printf '%s\n' "$f" >"$T/other/$f.md"; done
printf 'keep\n' >"$T/other/hodd/keep"
git -C "$T/other" add theirs.md staged.md mine.md hodd/keep
git -C "$T/other" commit -qm base
git -C "$T/other" push -q origin HEAD:main
git clone -q "$T/remote.git" "$T/home"; who "$T/home"

# afar <file> <text> — another machine ships a change
afar() {
  git -C "$T/other" pull -q --no-rebase origin main >/dev/null 2>&1
  printf '%s\n' "$2" >"$T/other/$1"
  git -C "$T/other" commit -qm "afar $1" -- "$1"
  git -C "$T/other" push -q origin HEAD:main
}
hs() { YMIR_HOME="$T/home" bash "$DOOR" "$@" >"$T/out" 2>&1; }
origin_says() { git -C "$T/remote.git" show "main:$1"; }

echo "test_home_sync_dirty_tree"
# origin moves on a file another seat holds dirty here, and another holds a staged file
afar theirs.md "theirs from afar"
printf 'half written here\n' >"$T/home/theirs.md"
printf 'staged by another\n' >"$T/home/staged.md"; git -C "$T/home" add staged.md

if hs begin; then ok "begin exits 0 with another seat's dirty file in the way"; else bad "begin refused: $(cat "$T/out")"; fi
if grep -qE 'in the way: (theirs|staged)\.md' "$T/out"; then ok "begin names the file in the way"; else bad "begin did not name it: $(cat "$T/out")"; fi

printf 'my edit\n' >"$T/home/mine.md"
if hs ship "my edit" mine.md; then ok "ship succeeds"; else bad "ship failed: $(cat "$T/out")"; fi
[ "$(origin_says mine.md)" = "my edit" ] && ok "my path reached origin" || bad "my path is not on origin"
[ "$(origin_says theirs.md)" = "theirs from afar" ] && ok "origin's newer file stands" || bad "origin's file was overwritten"
[ "$(origin_says staged.md)" = staged ] && ok "another seat's staged file was not shipped" || bad "their staged file was committed"
[ "$(cat "$T/home/theirs.md")" = "half written here" ] && ok "their dirty file is untouched" || bad "their dirty file changed"
[ "$(git -C "$T/home" diff --cached --name-only)" = staged.md ] && ok "their staging is untouched" || bad "their index changed: $(git -C "$T/home" diff --cached --name-only)"
[ "$(git -C "$T/home" worktree list | wc -l)" = 1 ] && ok "the temporary worktree is gone" || bad "a worktree was left: $(git -C "$T/home" worktree list)"

# a real conflict on my own path is refused, and nothing is pushed over it
afar mine.md "mine from afar"
printf 'mine again\n' >"$T/home/mine.md"
hs ship "clash" mine.md; got=$?
[ "$got" = 3 ] && ok "a real conflict exits 3" || bad "conflict exit was $got: $(cat "$T/out")"
[ "$(origin_says mine.md)" = "mine from afar" ] && ok "origin was not overwritten" || bad "origin was overwritten"

# a merge another seat left open is refused, not aborted
git -C "$T/home" reset -q --hard HEAD   # clobber-ok: the test's own temp repo
git -C "$T/home" merge --no-edit origin/main >/dev/null 2>&1
[ -f "$T/home/.git/MERGE_HEAD" ] || bad "the fixture opened no merge"
afar theirs.md "more from afar"
hs begin; got=$?
if [ "$got" = 3 ] && [ -f "$T/home/.git/MERGE_HEAD" ]; then ok "an open merge is refused and left open"; else bad "open merge: exit $got"; fi
exit "$rc"
