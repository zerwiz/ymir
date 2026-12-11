#!/usr/bin/env bash
# The seat says loudly when its repo or its home is behind origin (plan 405, F11).
#
# Measured 2026-12-10: a seat's own Ymir checkout was 2534 commits behind origin/main and its home 61
# behind, and nothing said so: every session started from old code and an old ledger. Now the Sága
# head carries the verdict of bin/time/seat-currency.sh:
#   * behind -> one loud line per tree, with the count and the one safe command (a fast-forward);
#   * current -> silence in the head (the door says "current" when asked directly);
#   * the fetch is bounded and skipped under YMIR_OFFLINE=1, and a dirty or diverged tree is named,
#     never pulled: this door changes nothing.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
DOOR="$root/bin/time/seat-currency.sh"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }
G=(env GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t git)

mk() {  # <name> -> a bare origin and a clone of it
  git init -q --bare --initial-branch=main "$t/$1.git"
  git clone -q "$t/$1.git" "$t/$1" 2>/dev/null
  echo a > "$t/$1/f"; git -C "$t/$1" add f; "${G[@]}" -C "$t/$1" commit -qm a; git -C "$t/$1" push -q origin main
}
ahead() {  # <name> <n> — origin gains n commits this clone lacks
  rm -rf "$t/$1-other"; git clone -q "$t/$1.git" "$t/$1-other"
  for i in $(seq "$2"); do echo "$i" >> "$t/$1-other/f"; "${G[@]}" -C "$t/$1-other" commit -qam "c$i"; done
  git -C "$t/$1-other" push -q origin main
}
mk repo; mk home

out="$(bash "$DOOR" --repo "$t/repo" --home "$t/home" 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'current' && ok "current trees: exit 0, said current" || bad "current rc $rc: $out"
out="$(bash "$DOOR" --repo "$t/repo" --home "$t/home" --head 2>&1)"
[ -z "$out" ] && ok "current trees: the head stays silent" || bad "head not silent: $out"

ahead repo 3; ahead home 2
out="$(bash "$DOOR" --repo "$t/repo" --home "$t/home" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a tree behind origin: exit 1" || bad "behind rc $rc: $out"
printf '%s' "$out" | grep -q 'repo.*3 commit(s) behind' && ok "the repo's count is named" || bad "repo count: $out"
printf '%s' "$out" | grep -q 'home.*2 commit(s) behind' && ok "the home's count is named" || bad "home count: $out"
printf '%s' "$out" | grep -q "pull --ff-only" && ok "the one safe command is named" || bad "no remedy: $out"
[ "$(git -C "$t/repo" rev-list --count HEAD)" = 1 ] && ok "the door pulled nothing" || bad "the door moved the repo"
out="$(bash "$DOOR" --repo "$t/repo" --home "$t/home" --head 2>&1)"
printf '%s' "$out" | grep -q 'BEHIND' && ok "the head says it loudly" || bad "head: $out"

out="$(YMIR_OFFLINE=1 bash "$DOOR" --repo "$t/repo" --home "$t/home" 2>&1)"
printf '%s' "$out" | grep -qi 'unverified\|not fetched' && ok "YMIR_OFFLINE=1: no fetch, and it says so" || bad "offline: $out"

echo local > "$t/home/g"; git -C "$t/home" add g; "${G[@]}" -C "$t/home" commit -qm local
out="$(bash "$DOOR" --repo "$t/repo" --home "$t/home" 2>&1)"
printf '%s' "$out" | grep -q 'home.*diverged' && ok "a diverged home is named diverged, not told to fast-forward" || bad "diverged: $out"

grep -q 'seat-currency.sh' "$root/bin/time/saga-session-start.sh" && ok "the Sága head asks the door" || bad "the Sága head does not ask the door"

[ "$fail" = 0 ] && echo "PASS the seat says when it is behind" || { echo "FAIL seat currency"; exit 1; }
