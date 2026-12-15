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
[ "${SPAWN_SLEEP:-0}" = 0 ] || sleep "$SPAWN_SLEEP"
SP
# a stand-in for bin/agents/eindri-dispatch.sh steer: the inbox file IS the steer, and no live lane is typed into
cat >"$T/steer" <<'SD'
#!/usr/bin/env bash
id="$2"; mkdir -p "$BROKK_DATA_OVERRIDE/$id/inbox"
n=1; while [ -e "$BROKK_DATA_OVERRIDE/$id/inbox/steer-$n.md" ]; do n=$((n+1)); done
printf '# steer (stub → Eindri %s)\n%s\n' "$id" "$3" >"$BROKK_DATA_OVERRIDE/$id/inbox/steer-$n.md"
printf '%s\n' "$*" >>"$STEER_LOG"
SD
chmod +x "$T/bin/gh" "$T/spawn" "$T/steer"
verdict() { printf 'judged-head: %s\nverdict: NEEDS-REWORK\n## Findings\n1. fix the help line in gather.sh\n' "$1" \
  >"$T/state/eindri-reports/pr-o--r-7-review.md"; }
run() { PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE="$T/data" YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="${PROJ:-$T/proj}" \
  YMIR_REWORK_REPLY_TO="${RTO:-}" YMIR_STEER_DOOR="${STEERDOOR:-$T/steer}" STEER_LOG="$T/steer.log" \
  bash "$ROOT/bin/forge/rework-spawn.sh" "$@" --repo o/r >"$T/out" 2>&1; }
HOST="$(hostname -s 2>/dev/null || uname -n)"

# the seat's figures come from the home's agents.yaml; an empty one here keeps the live home out of the test.
# Point agents-config's state root at the temp dir too, so its resolved cache can never come from the live home.
export YMIR_AGENTS_YAML="$T/agents.yaml" YMIR_STATE_DIR="$T/state"; : >"$YMIR_AGENTS_YAML"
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

# ONE WORKER PER PR, whoever seated it (2026-12-10): a live rework errand seated by another road holds the PR — and
# the new head's items go INTO that errand's inbox, once per head, and the door answers `held` (exit 3). Answering 0
# here let judge-merge settle a NEEDS-REWORK no worker ever received (judge of #1037, 2026-12-10).
rm -rf "$T/state/.rework" "$T/data/rework-7"; : >"$T/log"; : >"$T/steer.log"
printf '5555555%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"
printf 'working: launched by hand\n' >"$T/state/rework-7.status"
run 7; rc=$?
ok "a live rework errand from another road: exit 3 (held, not success)" '[ $rc = 3 ]'
ok "a live rework errand from another road: nothing seated" '[ ! -s "$T/log" ]'
ok "the answer names the live errand" 'grep -q "rework-7 is still working on 7" "$T/out"'
ok "the answer says held, not settled" 'grep -q "held, not settled" "$T/out"'
ok "the steers go through the house steer door" '[ -s "$T/steer.log" ]'
ok "the new head's items are in the live errand's inbox" 'grep -q "fix the help line in gather.sh" "$T/data/rework-7/inbox/"*.md'
ok "the inbox hand names the head it is for" 'grep -q "5555555bbbbb" "$T/data/rework-7/inbox/"*.md'
ok "the inbox hand says the pull request and why it came there" 'grep -q "PR #7" "$T/data/rework-7/inbox/"*.md && grep -q "instead of a second worker" "$T/data/rework-7/inbox/"*.md'
before="$(ls "$T/data/rework-7/inbox" | wc -l)"
run 7; rc=$?
ok "a second pass over the same head is still held (3)" '[ $rc = 3 ]'
ok "a second pass over the same head hands nothing twice" "[ \"\$(ls \"\$T/data/rework-7/inbox\" | wc -l)\" = \"$before\" ]"
ok "the second pass says the items were already handed" 'grep -q "already handed" "$T/out"'
# no steer door on this seat: the inbox file is written directly, in the door's own shape, and it is still a hold
rm -rf "$T/state/.rework" "$T/data/rework-7"; : >"$T/log"
STEERDOOR=/nonexistent/steer run 7; rc=$?
ok "a seat with no steer door still hands the items (exit 3)" '[ $rc = 3 ] && [ ! -s "$T/log" ]'
ok "a seat with no steer door writes the inbox file itself" 'grep -q "fix the help line in gather.sh" "$T/data/rework-7/inbox/steer-1.md"'
# an inbox that takes nothing is a FAULT, not a hold: nothing was handed, so nothing is called held
rm -rf "$T/state/.rework"; : >"$T/log"
PATH="$T/bin:$PATH" GH_HEAD_FILE="$T/head" SPAWN_LOG="$T/log" BROKK_STATE_OVERRIDE="$T/state" \
  BROKK_DATA_OVERRIDE=/proc/no-such-inbox YMIR_REWORK_SPAWN="$T/spawn" YMIR_REWORK_PROJECT="$T/proj" \
  YMIR_STEER_DOOR=/nonexistent/steer \
  bash "$ROOT/bin/forge/rework-spawn.sh" 7 --repo o/r >"$T/out" 2>&1; rc=$?
ok "an inbox that takes nothing: exit 1, nothing seated" '[ $rc = 1 ] && [ ! -s "$T/log" ]'
ok "an inbox that takes nothing says so" 'grep -q "its inbox" "$T/out" && grep -q "took nothing" "$T/out"'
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

# a ceiling on local rework workers (plan 407): with two live ones a third waits (4) and no attempt is counted
rm -rf "$T/state/.rework" "$T/state"/rework-*.status; : >"$T/log"
printf 'working: a\n' >"$T/state/rework-91.status"; printf 'working: b\n' >"$T/state/rework-92.status"
printf '7777777%s' "${HEAD2:7}" >"$T/head"; verdict "$(cat "$T/head")"
run 7; rc=$?
ok "at the ceiling: exit 4" '[ $rc = 4 ]'
ok "at the ceiling: nothing seated, no attempt counted" '[ ! -s "$T/log" ] && ! grep -rqs "$(cat "$T/head")" "$T/state/.rework"'
YMIR_REWORK_MAX_LIVE=0 run 7; rc=$?
ok "a ceiling of 0 lifts it" '[ $rc = 0 ] && [ "$(grep -c . "$T/log")" = 1 ]'

# P-0119: the rework smith runs on the harness and model the home names for sindri, not a hard-coded pi
fresh_case() { rm -rf "$T/state/.rework" "$T/state/breaker" "$T/state"/rework-* "$T/data"/rework-7-*; : >"$T/log"; rm -f "$T/state/eindri-reports"/*; printf '%s' "$HEAD1" >"$T/head"; }
fresh_case; verdict "$HEAD1"
printf 'agents:\n  sindri: { model: opus, harness: claude }\n' >"$YMIR_AGENTS_YAML"
run 7; ok "the configured harness and model seat the rework" 'grep -q -- "--harness claude --model opus" "$T/log"'
: >"$YMIR_AGENTS_YAML"
# P-0119: with no explicit sindri row, the derived defaults (default_model, the online harness)
# are not the operator's word for the smith: the rework falls back to --harness pi and no --model.
fresh_case; verdict "$HEAD1"
run 7; rc=$?
ok "an empty agents.yaml still seats (exit 0)" '[ $rc = 0 ]'
ok "an empty agents.yaml falls back to --harness pi" 'grep -q -- "--harness pi" "$T/log"'
ok "an empty agents.yaml passes no --model" '! grep -q -- "--model" "$T/log"'
fresh_case; verdict "$HEAD1"
printf 'agents:\n  sindri: { harness: pi }\n' >"$YMIR_AGENTS_YAML"
run 7
ok "harness pi with no model passes no model (not '/')" 'grep -q -- "--harness pi" "$T/log" && ! grep -q -- "--model" "$T/log"'
fresh_case; verdict "$HEAD1"
printf 'default_model: z-ai/glm-5\ndefault_harness: opencode\n' >"$YMIR_AGENTS_YAML"
run 7
ok "default_model alone does not choose the smith" 'grep -q -- "--harness pi" "$T/log" && ! grep -q -- "--model" "$T/log"'
# A model-only row (no harness) is seated on pi, so its model carries pi's provider name, not opencode's.
fresh_case; verdict "$HEAD1"
printf 'harness:\n  providers:\n    openrouter: { pi: orouter }\nagents:\n  sindri: { model: openrouter/x-ai/grok }\n' >"$YMIR_AGENTS_YAML"
run 7
ok "a model-only row seats pi with the pi-form model" 'grep -q -- "--harness pi --model orouter/x-ai/grok" "$T/log"'
fresh_case; verdict "$HEAD1"
printf 'harness:\n  providers:\n    openrouter: { pi: orouter }\nagents:\n  sindri: openrouter/x-ai/grok\n' >"$YMIR_AGENTS_YAML"
run 7
ok "the string form seats pi with the pi-form model" 'grep -q -- "--harness pi --model orouter/x-ai/grok" "$T/log"'
fresh_case; verdict "$HEAD1"
printf 'harness:\n  providers:\n    openrouter: { pi: orouter }\nagents:\n  sindri: { model: openrouter/x-ai/grok, harness: opencode }\n' >"$YMIR_AGENTS_YAML"
run 7
ok "an opencode row keeps the provider's own name" 'grep -q -- "--harness opencode --model openrouter/x-ai/grok" "$T/log"'
# A bare model id has no provider to rename: it is passed as it stands, never as "opus/".
fresh_case; verdict "$HEAD1"
printf 'agents:\n  sindri: opus\n' >"$YMIR_AGENTS_YAML"
run 7
ok "a bare model id seats as it stands" 'grep -q -- "--harness pi --model opus --effort" "$T/log" && ! grep -q -- "--model opus/" "$T/log"'
# harness: default is no choice: the rework seats pi, and the model is formatted for pi.
fresh_case; verdict "$HEAD1"
printf 'harness:\n  providers:\n    openrouter: { pi: orouter }\nagents:\n  sindri: { model: openrouter/x-ai/grok, harness: default }\n' >"$YMIR_AGENTS_YAML"
run 7
ok "harness: default seats pi with the pi-form model" 'grep -q -- "--harness pi --model orouter/x-ai/grok" "$T/log"'
: >"$YMIR_AGENTS_YAML"
# P-0108: a judge seated from an errand's own done files <errand>-review.md, not pr-<owner>--<repo>-<n>-review
fresh_case; verdict "$HEAD1"; mv "$T/state/eindri-reports/pr-o--r-7-review.md" "$T/state/eindri-reports/plan9-freshness-review.md"
run 7; rc=$?; ok "an errand-named review is found by its judged head" '[ $rc = 0 ] && [ "$(grep -c . "$T/log")" = 1 ]'
# P-0044: the items handed in by the caller are enough when no report stands on this shelf (a cross-repo judge)
fresh_case
YMIR_REWORK_ITEMS="1. fix the other repo" run 7; rc=$?
ok "handed items seat a rework with no report" '[ $rc = 0 ] && grep -q "fix the other repo" "$T/data/rework-7-1111111/brief.md"'

# P-0192: two callers at once for the same pull request and head seat ONE worker, not two in one worktree.
fresh_case; verdict "$HEAD1"
( SPAWN_SLEEP=1 run 7 >/dev/null 2>&1 ) &
p1=$!
sleep 0.2
( SPAWN_SLEEP=1 run 7 >/dev/null 2>&1 ) &
p2=$!
wait "$p1" "$p2"
ok "two concurrent callers on one PR/head: one worker seated" '[ "$(grep -c . "$T/log")" = 1 ]'
rm -f "$T/state/.rework"/seat-*.lock

printf 'rework-spawn: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
