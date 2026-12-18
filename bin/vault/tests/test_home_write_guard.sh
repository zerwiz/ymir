#!/usr/bin/env bash
# test_home_write_guard.sh — the home refuses a commit written outside its door (plan 442).
#
#   bash bin/vault/tests/test_home_write_guard.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home"
unset BROKK_STATE_OVERRIDE BROKK_CONFIG_OVERRIDE BROKK_DATA_OVERRIDE BROKK_HOME BROKK_ROOT_OVERRIDE YMIR_CONFIG_OVERRIDE YMIR_DATA_DIR YMIR_SETTINGS_DIR
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }
who() { git -C "$1" config user.name tester; git -C "$1" config user.email tester@example.org; git -C "$1" config commit.gpgsign false; }

git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/home" 2>/dev/null; who "$T/home"
mkdir -p "$T/home/hodd/memory"
printf 'one\n' >"$T/home/hodd/note.md"
git -C "$T/home" add hodd/note.md
git -C "$T/home" commit -qm base
git -C "$T/home" push -q origin HEAD:main
YMIR_HOME="$T/home" bash "$ROOT/bin/gates/guards/hoard-guard.sh" --install >/dev/null 2>&1

echo "test_home_write_guard"
# 1. a direct edit + git commit is refused, and names the owner
printf 'two\n' >"$T/home/hodd/note.md"
git -C "$T/home" add hodd/note.md
out="$({ git -C "$T/home" commit -qm "hand edit" 2>&1; } || true)"
if git -C "$T/home" log -1 --format=%s | grep -qx "hand edit"; then bad "a direct commit in the home was allowed"; else ok "a direct commit in the home is refused"; fi
case "$out" in *"written outside the home door"*|*"home-write-guard"*) ok "the refusal names the write guard" ;; *) bad "the refusal did not name the guard: $out" ;; esac
case "$out" in *"owner: the home door"*) ok "the refusal names the owner of the path" ;; *) bad "the refusal did not name the owner: $out" ;; esac

# 2. the door ships it and its stamp passes both hooks
YMIR_HOME="$T/home" HOME_SYNC_TRIES=1 bash "$ROOT/bin/vault/home-sync.sh" ship "door edit" hodd/note.md >"$T/out" 2>&1
if [ "$(git -C "$T/home" log -1 --format=%s)" = "door edit" ]; then ok "the home door ships the change"; else bad "ship failed: $(cat "$T/out")"; fi
git -C "$T/home" log -1 --format=%B | grep -q '^Home-Sync:' && ok "the door stamps the commit" || bad "the door did not stamp the commit"

# 3. a retired path is refused even through the door
mkdir -p "$T/home/hodd/saves/assistant/seat-a/2026-01-01"
printf 'save\n' >"$T/home/hodd/saves/assistant/seat-a/2026-01-01/x.md"
out="$(YMIR_HOME="$T/home" HOME_SYNC_TRIES=1 bash "$ROOT/bin/vault/home-sync.sh" ship "save" hodd/saves/assistant/seat-a/2026-01-01/x.md 2>&1 || true)"
case "$out" in *"retired"*|*"home-write-guard"*) ok "a retired saves path is refused" ;; *) bad "the retired path was not refused: $out" ;; esac
[ "$(git -C "$T/home" log -1 --format=%s)" = "door edit" ] && ok "nothing was committed for the retired path" || bad "a commit was made for the retired path"

# 4. a bare deletion is refused (Rule 11)
git -C "$T/home" rm -q hodd/note.md
out="$({ git -C "$T/home" commit -qm "delete it" 2>&1; } || true)"
case "$out" in *"never deleted"*|*"home-write-guard"*) ok "a tracked deletion is refused" ;; *) bad "the deletion was not refused: $out" ;; esac
# 5. retired paths are refused in their canonical private-hodd spelling too (hodd -> private-hodd)
git -C "$T/home" reset -q -- hodd/note.md 2>/dev/null || true
git -C "$T/home" checkout -q -- hodd/note.md 2>/dev/null || true
git -C "$T/home" reset -q                                   # drop the stale staged hodd/saves path from case 3
mkdir -p "$T/home/private-hodd/saves/assistant/seat-a/2026-01-01"
printf 'save\n' >"$T/home/private-hodd/saves/assistant/seat-a/2026-01-01/y.md"
git -C "$T/home" add private-hodd/saves/assistant/seat-a/2026-01-01/y.md
out="$({ git -C "$T/home" commit -qm "retired via private-hodd" 2>&1; } || true)"
case "$out" in *"retired (plan 442)"*"private-hodd/saves/assistant/seat-a/2026-01-01/y.md"*|*"private-hodd/saves/assistant/seat-a/2026-01-01/y.md"*"retired (plan 442)"*)
  ok "a retired private-hodd path is refused by the ward" ;;
  *) bad "the private-hodd retired path was not refused or was not named: $out" ;; esac
exit "$rc"
