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
# ── a shelf that is a symlink (hodd -> private-hodd): ship, dry-run and filter-check read the tracked path ──
T2="$T/symlink"; mkdir -p "$T2"
git init -q --bare -b main "$T2/remote.git"
git clone -q "$T2/remote.git" "$T2/seed" 2>/dev/null; who "$T2/seed"
mkdir -p "$T2/seed/private-hodd/memory"
printf 'one\n' >"$T2/seed/private-hodd/notes.md"
printf '{"n":0}\n' >"$T2/seed/private-hodd/memory/telegram.jsonl"
printf 'private-hodd/memory/*.jsonl filter=gna-redact\n' >"$T2/seed/.gitattributes"
git -C "$T2/seed" add .gitattributes private-hodd; git -C "$T2/seed" commit -qm base; git -C "$T2/seed" push -q origin HEAD:main
git clone -q "$T2/remote.git" "$T2/home"; who "$T2/home"
printf '/hodd\n' >>"$T2/home/.git/info/exclude"
ln -s private-hodd "$T2/home/hodd"
hs2() { YMIR_HOME="$T2/home" bash "$DOOR" "$@" >"$T2/out" 2>&1; }
printf 'two\n' >"$T2/home/private-hodd/notes.md"
if hs2 ship --dry-run "via hodd" hodd/notes.md; then
  grep -q "private-hodd/notes.md" "$T2/out" && ok "dry-run canonicalizes hodd/... to the tracked private-hodd path" || bad "dry-run did not show the tracked path: $(cat "$T2/out")"
else bad "dry-run failed: $(cat "$T2/out")"; fi
if hs2 ship "via hodd" hodd/notes.md; then ok "ship through the symlinked shelf lands"; else bad "ship through the symlinked shelf refused: $(tail -3 "$T2/out")"; fi
[ "$(git -C "$T2/remote.git" show main:private-hodd/notes.md 2>/dev/null)" = two ] && ok "the write through hodd/... reached origin at private-hodd/notes.md" || bad "the write through hodd/... did not reach origin"
if hs2 filter-check hodd/memory/telegram.jsonl; then bad "filter-check passed an unconfigured filter through the symlinked shelf: $(cat "$T2/out")"
else
  grep -q "private-hodd/memory/telegram.jsonl" "$T2/out" && ok "filter-check names the canonical private-hodd path for a hodd/... path" || bad "filter-check did not name the canonical path: $(cat "$T2/out")"
fi
git -C "$T2/home" config filter.gna-redact.clean cat
git -C "$T2/home" config filter.gna-redact.smudge cat
git -C "$T2/home" config filter.gna-redact.required true
if hs2 filter-check hodd/memory/telegram.jsonl; then ok "filter-check passes a hodd/... path once its filter is seated"; else bad "filter-check failed after seating the filter: $(cat "$T2/out")"; fi
exit "$rc"
