#!/usr/bin/env bash
# test_rework_spawn.sh — the fix step seats a worker the spawn road accepts, bounded per pull request.
# Every outside door is mocked: gh answers from a file, the spawn road is a stub that records its call and
# runs einherjar-spawn's own brief checks (a # Task section, the delivery contract). Nothing live is touched.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { if eval "$2"; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; fi; }

mkdir -p "$T/bin" "$T/state/eindri-reports" "$T/data" "$T/proj"
git -C "$T/proj" init -q
HEAD1=1111111aaaaaaa0000000000000000000000000000; HEAD2=2222222bbbbbbb0000000000000000000000000000
printf '%s' "$HEAD1" >"$T/head"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '{"headRefOid":"%s","headRefName":"eindri/x","title":"t","url":"https://example.invalid/pr/7","isDraft":false,"state":"OPEN"}' "$(cat "$GH_HEAD_FILE")"
GH
cat >"$T/spawn" <<'SP'
#!/usr/bin/env bash
id="$1"; b="$BROKK_DATA_OVERRIDE/$id/brief.md"
[ -f "$b" ] || { echo "no brief at $b" >&2; exit 1; }
grep -q '^Delivery contract: mode=local-only' "$b" || { echo "no contract" >&2; exit 1; }
t="$(sed -n '/^# Task/,/^# \(Delivery contract\|Setup\|Rules\)/{ /^# /d; p; }' "$b")"
[ "${#t}" -gt 1 ] || { echo "no # Task" >&2; exit 1; }
printf '%s %s\n' "$id" "$2" >>"$SPAWN_LOG"
SP
chmod +x "$T/bin/gh" "$T/spawn"
verdict() { printf 'judged-head: %s\nverdict: NEEDS-REWORK\n## Findings\n1. fix the help line in gather.sh\n' "$1" \
  >"$T/state/eindri-reports/pr-o--r-7-review.md"; }
run() { PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE="$T/data" YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="${PROJ:-$T/proj}" \
  bash "$ROOT/bin/forge/rework-spawn.sh" "$@" --repo o/r >"$T/out" 2>&1; }

# usage: a missing or non-numeric pull request is refused before anything is read
run; ok "no PR is usage (2)" '[ $? = 2 ]'
run "7;x"; ok "a non-numeric PR is usage (2)" '[ $? = 2 ]'
# no verdict for this head: nothing to do, nothing seated
run 7; ok "no verdict: exit 0" '[ $? = 0 ]'; ok "no verdict: nothing seated" '[ ! -s "$T/log" ]'
# a NEEDS-REWORK at this head: one worker, a brief the spawn accepts, the item verbatim
verdict "$HEAD1"
run 7; rc=$?; ok "seated (exit 0)" '[ $rc = 0 ]'; ok "one spawn" '[ "$(grep -c . "$T/log")" = 1 ]'
ok "the id names the head" 'grep -q "^rework-7-1111111 " "$T/log"'
ok "the brief carries the item verbatim" 'grep -q "fix the help line in gather.sh" "$T/data/rework-7-1111111/brief.md"'
# the same head again: no second worker while the first one's push is awaited
run 7; ok "same head: exit 0" '[ $? = 0 ]'; ok "same head: still one spawn" '[ "$(grep -c . "$T/log")" = 1 ]'
# new heads: counted per PULL REQUEST, so the third push is the last worker
printf '%s' "$HEAD2" >"$T/head"; verdict "$HEAD2"; run 7
printf '3333333%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"; run 7
ok "three heads: three spawns" '[ "$(grep -c . "$T/log")" = 3 ]'
printf '4444444%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"; run 7; rc=$?
ok "the fourth head is refused (exit 1)" '[ $rc = 1 ]'; ok "no fourth spawn" '[ "$(grep -c . "$T/log")" = 3 ]'
ok "the refusal says a person should read it" 'grep -q "a person should read it" "$T/out"'
# a project that is not a git tree (the pin's release folder) is refused, never handed to the spawn
rm -rf "$T/state/.rework"; mkdir -p "$T/notgit"; PROJ="$T/notgit" run 7; rc=$?
ok "not a git tree: exit 1" '[ $rc = 1 ]'; ok "not a git tree: named" 'grep -q "not a git working tree" "$T/out"'

printf 'rework-spawn: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
