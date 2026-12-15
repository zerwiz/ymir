#!/usr/bin/env bash
# test_seat_launch_and_names.sh — what a seat is launched with, and what it is called.
#
#   1 · on the pane-run road a Claude seat's flags reach `claude` as FLAGS: herdr's own `--` is not typed
#       into the pane, so the permission profile and the model apply and the prompt is the brief
#   2 · two errands whose requests open with the same words get two names and two briefs
#   3 · the same request asked twice is two errands too, and a dry run reserves no name
#
# FENCED: a scratch HOME and state, a fake herdr and a fake claude. No real pane, seat or home is touched.
#
#   bash bin/seat/tests/test_seat_launch_and_names.sh
# Exit: 0 every case holds · 1 a case failed.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fail=0
good() { printf '  ok   %s\n' "$1"; }
bad()  { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '       %s\n' "$(printf '%s' "$2" | tail -c 900)"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

while IFS= read -r v; do unset "$v"; done < <(env | sed -n 's/^\(\(YMIR\|BROKK\|HERDR\|HERMES\|FLEET\)[A-Z0-9_]*\)=.*/\1/p')
unset TMUX
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" XDG_CONFIG_HOME="$T/home/.config" YMIR_HOME="$T/home/ymir"
export YMIR_STATE_DIR="$YMIR_HOME/state" YMIR_DATA_DIR="$YMIR_HOME/hodd/data" YMIR_SETTINGS_DIR="$YMIR_HOME/config"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export YMIR_NO_INJECT=1 YMIR_CLAIMS=off YMIR_HERDR_AGENT_WAIT=0 YMIR_AGENT_SCOPE=0 YMIR_DISPATCH_NO_HELM=1
export YMIR_ACCLAIM_WELL=/bin/true WELL_BRIEF_DOOR=/bin/true YMIR_AUTO_REVIEW=off YMIR_SEAT_SETTLE=1 YMIR_BUILDER_BUDGET_ENFORCE=0 YMIR_GOVERNOR=off
export HERDR_ENV=1 LAUNCHED="$T/launched"
export YMIR_CLAUDE_SEAT_CHECKS=" "   # no 20 s and 60 s look at a stand-in pane
export YMIR_TEST_ROOT="$T"
mkdir -p "$YMIR_STATE_DIR" "$YMIR_DATA_DIR" "$YMIR_SETTINGS_DIR" "$XDG_CONFIG_HOME" "$T/bin" "$LAUNCHED"

# a 0.7 herdr: its `agent` verbs name no --kind, so the harness is typed into the pane
cat >"$T/bin/herdr" <<'S'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "agent --help"|"agent ") printf '  herdr agent start <name> [--tab ID] -- <argv>\n  herdr agent send <t> <text>\n' ;;
  "agent get") printf '{"result":{"agent":{"agent":"claude","agent_status":"working","interactive_ready":true}}}\n' ;;
  "tab create") echo '{"result":{"tab":{"tab_id":"w9:t1"},"root_pane":{"pane_id":"w9:p9"}}}' ;;
  "pane run") printf '%s\n' "$4" >>"$LAUNCHED/lines" ;;
  "pane split") exit 1 ;;
  *) exit 0 ;;
esac
S
# the stand-in harness keeps each argument it was given, one per NUL
cat >"$T/bin/claude" <<'S'
#!/usr/bin/env bash
printf '%s\0' "$@" >"$LAUNCHED/argv"
S
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/bin/nohup"
chmod +x "$T/bin"/*; export PATH="$T/bin:$PATH"

PROJ="$T/project"; git init -q "$PROJ"; echo x >"$PROJ/README.md"; git -C "$PROJ" add README.md; git -C "$PROJ" commit -qm base
TASK="# Task

Forge the stand-in thing in the project: write the file, prove it with a command, and report what you found."

echo "test_seat_launch_and_names"
o="$(cd "$PROJ" && bash "$ROOT/bin/seat/herdr-run.sh" eindri --tab --main --kind claude --model sonnet --role sindri launch-claude -- "$TASK" 2>&1)"
line="$(grep -m1 ' claude ' "$LAUNCHED/lines" 2>/dev/null || true)"
if [ -z "$line" ]; then bad "no launch line was typed into the pane" "$o"
else
  # the typed line is quoted for a shell: run it as the pane would, against the stand-in harness
  bash -c "$(cat "$LAUNCHED/lines")" >/dev/null 2>&1
  mapfile -d '' -t argv <"$LAUNCHED/argv"
  [ "${argv[0]:-}" = --permission-mode ] && [ "${argv[1]:-}" = dontAsk ] \
    && good "the first argument is --permission-mode dontAsk" || bad "claude was given: ${argv[*]:0:4}" "$line"
  seps=0; at=-1; for i in "${!argv[@]}"; do [ "${argv[$i]}" = -- ] && { seps=$((seps+1)); at=$i; }; done
  [ "$seps" = 1 ] && good "one -- ends the flags" || bad "$seps '--' separators" "$line"
  [ "$at" -ge 0 ] && [ "$at" = "$(( ${#argv[@]} - 2 ))" ] && case "${argv[-1]}" in *"Forge the stand-in thing"*) true ;; *) false ;; esac \
    && good "the one argument after it is the brief" || bad "the prompt is not the brief" "${argv[*]: -2:1}"
  printf '%s\n' "${argv[@]:0:$((at<0?0:at))}" | grep -qx -- --settings \
    && good "the settings file is passed as a flag" || bad "--settings is not among the flags" "$line"
fi

BRIEFS="$YMIR_STATE_DIR/eindri-briefs"
OPEN="Read and follow the brief for this errand, then forge it in the project and report what you found:"
seat() { (cd "$PROJ" && timeout 60 bash "$ROOT/bin/agents/eindri-start.sh" "$OPEN $1" --main --tab --kind claude --role sindri 2>&1); }
label() { printf '%s\n' "$1" | sed -n '/^eindri-start\[1\]{role,seat,a2a,request,label}/,/^model\[1\]/p' | sed -n 's/.*,"\(sindri-[a-z0-9-]*\)"$/\1/p' | tail -1; }
a="$(label "$(seat 'the first one')")"; b="$(label "$(seat 'the second one')")"; c="$(label "$(seat 'the second one')")"
[ -n "$a" ] && [ -n "$b" ] && [ "$a" != "$b" ] && good "same opening words, two names ($a · $b)" || bad "names: '$a' '$b'" "$(seat x)"
[ -n "$c" ] && [ "$c" != "$b" ] && good "the same request twice is two errands ($c)" || bad "names: '$b' '$c'"
grep -qF 'the first one' "$BRIEFS/$a.md" 2>/dev/null && grep -qF 'the second one' "$BRIEFS/$b.md" 2>/dev/null \
  && good "each errand keeps its own brief" || bad "a brief was overwritten" "$(ls "$BRIEFS")"

before="$(ls "$BRIEFS" | wc -l)"
d1="$(cd "$PROJ" && bash "$ROOT/bin/agents/eindri-start.sh" "$OPEN a dry one" --dry-run --role sindri 2>&1)"
[ "$(ls "$BRIEFS" | wc -l)" = "$before" ] && good "a dry run reserves no name" || bad "the dry run wrote to the brief shelf" "$d1"
exit "$fail"
