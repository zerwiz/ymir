#!/usr/bin/env bash
# test_pgrep_self_match.sh — the self-matching wait is refused, the safe forms pass (2026-12-03).
# Fenced: throwaway files under one temp dir; nothing is run but the checker.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
C="$ROOT/bin/gates/checks/pgrep-self-match.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/pgrep-self.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
cmd() {  # <want rc> <label> <command>
  python3 "$C" --command "$3" 2>/dev/null; rc=$?
  [ "$rc" = "$1" ] && ok "$2" || bad "$2 (rc $rc): $3"
}
cmd 2 "a wait on its own words is refused"         'while pgrep -f "cargo build"; do sleep 5; done'
cmd 2 "pgrep -af counts too"                        'until ! pgrep -af "npm run dev" >/dev/null; do sleep 1; done'
cmd 2 "the same words elsewhere in the line count"  "cargo build & while pgrep -f '[c]argo build'; do sleep 1; done"
cmd 0 "the bracket form passes"                     "while pgrep -f '[c]argo build'; do sleep 5; done"
cmd 0 "pgrep -x passes"                             'while pgrep -x cargo; do sleep 5; done'
cmd 0 "a variable pattern is not guessed"           'while pgrep -f "$PAT"; do sleep 5; done'
cmd 0 "a command with no pgrep passes"              'ls -la'
cmd 0 "a heredoc body that quotes one is data"      $'cat > note.md <<\'EOF\'\nthe shell ran `while pgrep -f "seat-many.sh"; do sleep 5; done`\nEOF\ngit add note.md'
cmd 2 "a wait after a heredoc still counts"         $'cat > x <<EOF\nhi\nEOF\nwhile pgrep -f "cargo build"; do sleep 5; done'

mkdir -p "$TMP/skills" "$TMP/bin"
printf 'Wait for it: `while pgrep -f "vite preview"; do sleep 1; done`\n' >"$TMP/skills/bad.md"
printf 'Wait for it: `while pgrep -f "[v]ite preview"; do sleep 1; done`\n' >"$TMP/skills/good.md"
printf '#!/bin/sh\nwhile pgrep -f "watch-me"; do sleep 1; done\n' >"$TMP/bin/watch-me.sh"
printf '#!/bin/sh\nwhile pgrep -f "other-thing"; do sleep 1; done\n' >"$TMP/bin/waiter.sh"
env -C "$TMP" python3 "$C" skills/bad.md >/dev/null; [ $? = 1 ] && ok "a skill line that self-matches fails" || bad "skill line passed"
env -C "$TMP" python3 "$C" skills/good.md >/dev/null && ok "a bracketed skill line passes" || bad "good skill failed"
env -C "$TMP" python3 "$C" bin/watch-me.sh >/dev/null; [ $? = 1 ] && ok "a script whose own path matches fails" || bad "own-path script passed"
env -C "$TMP" python3 "$C" bin/waiter.sh >/dev/null && ok "a script waiting on another program passes" || bad "waiter failed"
python3 "$C" --tree "$ROOT" >/dev/null && ok "the tree is clean" || bad "the tree has a self-matching wait: $(python3 "$C" --tree "$ROOT" | head -3)"
exit "$fail"
