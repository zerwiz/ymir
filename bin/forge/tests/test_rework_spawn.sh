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
git -C "$T/proj" init -q; git -C "$T/proj" remote add origin https://github.com/o/r.git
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
printf '%s\n' "$*" >>"$SPAWN_LOG"
SP
chmod +x "$T/bin/gh" "$T/spawn"
verdict() { printf 'judged-head: %s\nverdict: NEEDS-REWORK\n## Findings\n1. fix the help line in gather.sh\n' "$1" \
  >"$T/state/eindri-reports/pr-o--r-7-review.md"; }
run() { PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE="$T/data" YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="${PROJ:-$T/proj}" \
  YMIR_REWORK_REPLY_TO="${RTO:-}" \
  bash "$ROOT/bin/forge/rework-spawn.sh" "$@" --repo o/r >"$T/out" 2>&1; }
HOST="$(hostname -s 2>/dev/null || uname -n)"

# usage: a missing or non-numeric pull request is refused before anything is read
run; ok "no PR is usage (2)" '[ $? = 2 ]'
run "7;x"; ok "a non-numeric PR is usage (2)" '[ $? = 2 ]'
# no verdict for this head: nothing to do, nothing seated
run 7; ok "no verdict: exit 0" '[ $? = 0 ]'; ok "no verdict: nothing seated" '[ ! -s "$T/log" ]'
# a NEEDS-REWORK at this head: one worker, a brief the spawn accepts, the item verbatim
verdict "$HEAD1"
run 7; rc=$?; ok "seated (exit 0)" '[ $rc = 0 ]'; ok "one spawn" '[ "$(grep -c . "$T/log")" = 1 ]'
ok "the id names the head" 'grep -q "^rework-7-1111111 " "$T/log"'
# the spawn call carries an EXPLICIT return address: run from a clock there is no pane, no hermes session and no arm
# of its own, so an address left to reply-to.sh resolves nothing and the spawn dies with exit 2 before a worker
# is seated (measured 2026-12-04). The address is this machine's arm holder unless the seat names another.
ok "the spawn call carries --reply-to arm:<machine>" "grep -q -- '--reply-to arm:$HOST' \"\$T/log\""
# an address the seat names wins, and the brief-shaped kinds are the only ones accepted
rm -rf "$T/state/.rework"; : >"$T/log"
RTO="issue:o/r#7" run 7; ok "a named address is passed through" "grep -q -- '--reply-to issue:o/r#7' \"\$T/log\""
rm -rf "$T/state/.rework"; : >"$T/log"
RTO="a-nonsense-address" run 7; rc=$?
ok "an address that names no road is refused (2)" '[ $rc = 2 ]'
ok "an address that names no road seats nothing" '[ ! -s "$T/log" ]'
rm -rf "$T/state/.rework"; : >"$T/log"
# the spawn road's own check (einherjar-spawn) accepts any heading that starts '# Task'; the brief pins the exact one
ok "the brief has the exact '# Task' heading" 'grep -qx "# Task" "$T/data/rework-7-1111111/brief.md"'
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
# an EMPTY project (judge-merge's clone_of named no clone) is refused before a brief is written — it never falls
# back to the door's own tree (judge of #998, 2026-12-05)
rm -rf "$T/state/.rework" "$T/data/rework-7-"*; : >"$T/log"
PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE="$T/data" YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="" \
  bash "$ROOT/bin/forge/rework-spawn.sh" 7 --repo o/r >"$T/out" 2>&1; rc=$?
ok "empty project: exit 1" '[ $rc = 1 ]'; ok "empty project: nothing seated" '[ ! -s "$T/log" ]'
ok "empty project: no brief written" '! ls "$T/data"/rework-7-* >/dev/null 2>&1'
ok "empty project: named as empty, never checked against the door's own tree" 'grep -q "no local clone of o/r is named — set local_clone" "$T/out" && ! grep -q "is a clone of" "$T/out"'
PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE="$T/data" YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="" \
  bash "$ROOT/bin/forge/rework-spawn.sh" 7 --repo o/r --dry-run >"$T/out" 2>&1; rc=$?
ok "empty project, dry run: exit 1, nothing would seat" '[ $rc = 1 ] && ! grep -q would_seat "$T/out"'
# a clone of ANOTHER repository is refused the same way
mkdir -p "$T/other"; git -C "$T/other" init -q; git -C "$T/other" remote add origin git@github.com:x/y.git
PROJ="$T/other" run 7; rc=$?
ok "a clone of another repository: exit 1" '[ $rc = 1 ]'; ok "a clone of another repository: nothing seated" '[ ! -s "$T/log" ]'
ok "a clone of another repository: named" 'grep -q "is a clone of x/y" "$T/out"'
# the brief says, in one line, that this errand pushes despite the core's no-push law
run 7; ok "the brief names its push exception" 'grep -q "the core.s no-push law does not apply" "$T/data/rework-7-$(cut -c1-7 "$T/head")/brief.md"'

# the shelf it read is named when no verdict is found (a by-hand run from a seat reads that seat's shelf)
rm -rf "$T/state/.rework" "$T/state/eindri-reports"/*; printf '%s' "$HEAD1" >"$T/head"; : >"$T/log"
run 7; ok "no verdict: the shelf is named" 'grep -q "on the shelf $T/state/eindri-reports for 7" "$T/out"'
# a TOON-only report (no '## Findings', the shape every current judge writes): the items reach the brief one per line
cat >"$T/state/eindri-reports/pr-o--r-7-review.md" <<TOON
judged-head: $HEAD1

# The judgment

verdict[1]{result,count,list,seal}:
  "NEEDS-REWORK","2","1. rework-spawn.sh:91 reads a heading, so the fallback welds the items. 2. name the shelf, it said 'nothing'.","holds seal"
TOON
run 7; rc=$?; ok "TOON-only: seated (exit 0)" '[ $rc = 0 ]'
B="$T/data/rework-7-1111111/brief.md"
ok "TOON-only: item 1 on its own line" 'grep -qx "1. rework-spawn.sh:91 reads a heading, so the fallback welds the items." "$B"'
ok "TOON-only: item 2 on its own line" "grep -qx \"2. name the shelf, it said 'nothing'.\" \"\$B\""
ok "TOON-only: no welded TOON row in the brief" '! grep -q "verdict\[1\]\|holds seal" "$B"'
# judge-merge's own extraction wins over the report (YMIR_REWORK_ITEMS)
rm -rf "$T/state/.rework" "$T/data/rework-7-1111111"
YMIR_REWORK_ITEMS=$'1. the handed item\n2. the second handed item' run 7
ok "handed items: used verbatim" 'grep -qx "2. the second handed item" "$T/data/rework-7-1111111/brief.md" && ! grep -q "reads a heading" "$T/data/rework-7-1111111/brief.md"'

# --help prints the whole header, through the exit line (a line added above cannot truncate it)
H="$(bash "$ROOT/bin/forge/rework-spawn.sh" --help)"
ok "--help carries the exit line" 'printf "%s\n" "$H" | grep -q "^Exit: 0 seated"'
ok "--help carries item 5" 'printf "%s\n" "$H" | grep -q "records the attempt"'

# ONE WORKER PER PR, whoever seated it (2026-12-10): a live rework errand seated by another road holds the PR
rm -rf "$T/state/.rework"; : >"$T/log"
printf '5555555%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"
printf 'working: launched by hand\n' >"$T/state/rework-7.status"
run 7; rc=$?
ok "a live rework errand from another road: exit 0" '[ $rc = 0 ]'
ok "a live rework errand from another road: nothing seated" '[ ! -s "$T/log" ]'
ok "the refusal names the live errand" 'grep -q "rework-7 is still working on 7" "$T/out"'
printf 'done: pushed\n' >>"$T/state/rework-7.status"
run 7 >/dev/null 2>&1
ok "a finished errand does not hold the PR" '[ "$(grep -c . "$T/log")" = 1 ]'
printf 'working: still\n' >"$T/state/rework-7-old.status"; touch -d '3 hours ago' "$T/state/rework-7-old.status"
rm -rf "$T/state/.rework"; : >"$T/log"; printf '6666666%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"
run 7 >/dev/null 2>&1
ok "a status older than two hours does not hold the PR" '[ "$(grep -c . "$T/log")" = 1 ]'
ok "the brief tells the worker not to wait for CI" 'grep -q "Do not wait for CI" "$T/data/rework-7-6666666/brief.md"'
ok "the brief asks the class fixed, not the line" 'grep -q "Fix the class, not the line" "$T/data/rework-7-6666666/brief.md"'
ok "the brief names the wards to run, as a command" 'grep -q "bash bin/gates/guards.sh --base origin/main" "$T/data/rework-7-6666666/brief.md"'

printf 'rework-spawn: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
