#!/usr/bin/env bash
# test_home_sync_tracked_ignored.sh — `ship` carries a TRACKED file under an ignored folder (the vault), and still
# refuses an UNTRACKED one there, so nothing new under an ignored folder enters the home by this door.
#
#   bash bin/vault/tests/test_home_sync_tracked_ignored.sh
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
git clone -q "$T/remote.git" "$T/seed" 2>/dev/null; who "$T/seed"
mkdir -p "$T/seed/hodd/secrets"
printf 'hodd/secrets\n' >"$T/seed/.gitignore"
printf 'sealed-1\n' >"$T/seed/hodd/secrets/vault.age"
git -C "$T/seed" add .gitignore; git -C "$T/seed" add -f hodd/secrets/vault.age
git -C "$T/seed" commit -qm base; git -C "$T/seed" push -q origin HEAD:main
git clone -q "$T/remote.git" "$T/home"; who "$T/home"
hs() { YMIR_HOME="$T/home" bash "$DOOR" "$@" >"$T/out" 2>&1; }

echo "test_home_sync_tracked_ignored"
printf 'sealed-2\n' >"$T/home/hodd/secrets/vault.age"
if hs ship "vault" hodd/secrets/vault.age; then ok "ship carries a tracked file under an ignored folder"; else bad "ship refused: $(tail -3 "$T/out")"; fi
[ "$(git -C "$T/remote.git" show main:hodd/secrets/vault.age)" = sealed-2 ] && ok "the new vault reached origin" || bad "origin still has the old vault"

printf 'never\n' >"$T/home/hodd/secrets/new.age"
if hs ship "new" hodd/secrets/new.age; then bad "an untracked file under an ignored folder was shipped"; else ok "an untracked ignored file is still refused"; fi
git -C "$T/remote.git" show main:hodd/secrets/new.age >/dev/null 2>&1 && bad "the untracked file reached origin" || ok "nothing new under the ignored folder reached origin"
exit "$rc"
