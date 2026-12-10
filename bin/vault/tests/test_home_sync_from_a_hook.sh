#!/usr/bin/env bash
# test_home_sync_from_a_hook.sh — home-sync.sh called from inside a worktree's git hook works on the home,
# never on the repository whose hook called it.
#
# The fault (2026-12-10): the pre-push hook runs claim-guard -> claim.sh --sync -> home-sync.sh begin. In a
# linked worktree's hook git exports GIT_DIR, and `git -C <home> merge origin/main` then merged the CODE
# repository's main into the pushing branch, with the home as its work tree: the home's config/ was replaced
# by the code repository's symlink and its untracked files were lost.
#
#   bash bin/vault/tests/test_home_sync_from_a_hook.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/vault/home-sync.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.org GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.org
export GIT_CONFIG_GLOBAL=/dev/null

echo "test_home_sync_from_a_hook"

# the home: a tracked config/ directory, and an untracked file inside it
git init -q --bare -b main "$T/home.git"
git clone -q "$T/home.git" "$T/home" 2>/dev/null
mkdir -p "$T/home/config"; printf 'tracked\n' >"$T/home/config/cron.yaml"
git -C "$T/home" add config/cron.yaml; git -C "$T/home" commit -qm home; git -C "$T/home" push -q origin HEAD:main
printf 'local only\n' >"$T/home/config/box-watch.env"

# origin of the home moves on, so a begin that works on the home has something to bring in
git clone -q "$T/home.git" "$T/afar" 2>/dev/null
printf 'from afar\n' >"$T/afar/afar.md"; git -C "$T/afar" add afar.md; git -C "$T/afar" commit -qm afar
git -C "$T/afar" push -q origin HEAD:main

# the code repository: a branch cut before main gained a pyproject.toml and a tests/core/ file
git init -q --bare -b main "$T/code.git"
git clone -q "$T/code.git" "$T/code" 2>/dev/null
printf 'x\n' >"$T/code/README.md"; git -C "$T/code" add README.md; git -C "$T/code" commit -qm base
git -C "$T/code" push -q origin HEAD:main
git -C "$T/code" worktree add -q "$T/wt" -b feat
mkdir -p "$T/code/tests/core"; printf '[project]\n' >"$T/code/pyproject.toml"; printf 'x\n' >"$T/code/tests/core/t.py"
git -C "$T/code" add pyproject.toml tests/core/t.py; git -C "$T/code" commit -qm "main moves"; git -C "$T/code" push -q origin HEAD:main
git -C "$T/wt" fetch -q origin
printf 'feat\n' >"$T/wt/feat.md"; git -C "$T/wt" add feat.md; git -C "$T/wt" commit -qm feat
before="$(git -C "$T/wt" rev-parse HEAD)"

# the hook calls the door the way claim.sh --sync does
mkdir -p "$T/hooks"
cat >"$T/hooks/pre-push" <<HOOK
#!/usr/bin/env bash
YMIR_HOME="$T/home" bash "$DOOR" begin >"$T/hook.out" 2>&1
exit 0
HOOK
chmod +x "$T/hooks/pre-push"
git -C "$T/code" config core.hooksPath "$T/hooks"
git -C "$T/wt" push -q origin feat 2>/dev/null || bad "the push itself failed"

[ -d "$T/home/config" ] && [ ! -L "$T/home/config" ] && ok "the home's config/ is still a directory" \
  || bad "the home's config/ was replaced: $(ls -la "$T/home" | grep config)"
[ -f "$T/home/config/box-watch.env" ] && ok "the home's untracked file survives" || bad "the untracked file is gone"
[ -f "$T/home/config/cron.yaml" ] && ok "the home's tracked file survives" || bad "the tracked file is gone"
[ ! -e "$T/home/pyproject.toml" ] && [ ! -e "$T/home/tests/core/t.py" ] && ok "no code-repository file is written into the home" \
  || bad "the code repository's files landed in the home"
[ -f "$T/home/afar.md" ] && ok "begin brought the home's own origin in" || bad "the home was not synced: $(cat "$T/hook.out")"
[ "$(git -C "$T/wt" rev-parse HEAD)" = "$before" ] && ok "the pushing branch gained no merge commit" \
  || bad "the pushing branch moved: $(git -C "$T/wt" log --oneline -1)"
[ "$(git -C "$T/home" rev-parse --absolute-git-dir)" = "$T/home/.git" ] && ok "the home is still its own repository" \
  || bad "the home's git dir moved"

exit "$rc"
