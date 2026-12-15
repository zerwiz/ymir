#!/usr/bin/env bash
# test_dispatch_outside_pane.sh — eindri-start.sh from a shell that is not inside a herdr pane.
#
# A unit or a cron has no HERDR_ENV even while the herdr server runs. herdr-run's eindri verb (#1150,
# `can_seat_eindri`) seats such a dispatch when the server answers `status --json`, in a tab of the workspace the
# home names (YMIR_HERDR_WORKSPACE, default the `arm` workspace), never beside the operator's focused pane. This test
# guards that road through eindri-start.sh:
#
#   1 · with no HERDR_ENV and a server that answers, the worker is seated in herdr
#   2 · it is seated in a TAB of the `arm` workspace, and `herdr pane current` (the focused pane) is never asked
#   3 · YMIR_HERDR_OUTSIDE=0 keeps the in-pane-only rule: the dispatch is refused, named
#   4 · with no HERDR_ENV and no server answering, the dispatch is still refused, named (no fake seat)
#
# FENCED: a scratch HOME and state, a fake herdr and a fake claude. No real pane, seat or home is touched.
#
#   bash bin/agents/tests/test_dispatch_outside_pane.sh
# Exit: 0 every case holds · 1 a case failed.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fail=0
good() { printf '  ok   %s\n' "$1"; }
bad()  { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '       %s\n' "$(printf '%s' "$2" | tail -c 900)"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

while IFS= read -r v; do unset "$v"; done < <(env | sed -n 's/^\(\(YMIR\|BROKK\|HERDR\|HERMES\|FLEET\|ROOM\)[A-Z0-9_]*\)=.*/\1/p')
unset TMUX
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" XDG_CONFIG_HOME="$T/home/.config" YMIR_HOME="$T/home/ymir"
export YMIR_STATE_DIR="$YMIR_HOME/state" YMIR_DATA_DIR="$YMIR_HOME/hodd/data" YMIR_SETTINGS_DIR="$YMIR_HOME/config"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export YMIR_NO_INJECT=1 YMIR_CLAIMS=off YMIR_HERDR_AGENT_WAIT=0 YMIR_AGENT_SCOPE=0 YMIR_DISPATCH_NO_HELM=1
export YMIR_ACCLAIM_WELL=/bin/true WELL_BRIEF_DOOR=/bin/true YMIR_AUTO_REVIEW=off YMIR_SEAT_SETTLE=1 YMIR_BUILDER_BUDGET_ENFORCE=0 YMIR_GOVERNOR=off
export YMIR_CLAUDE_SEAT_CHECKS=" " CALLS="$T/calls"
export YMIR_TEST_ROOT="$T"
mkdir -p "$YMIR_STATE_DIR" "$YMIR_DATA_DIR" "$YMIR_SETTINGS_DIR" "$XDG_CONFIG_HOME" "$T/bin"

# a 0.7 herdr whose server answers unless $T/down exists; every verb it is asked is written down
cat >"$T/bin/herdr" <<S
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$CALLS"
[ -e "$T/down" ] && exit 1
case "\${1:-} \${2:-}" in
  "agent --help"|"agent ") printf '  herdr agent start <name> [--tab ID] -- <argv>\n  herdr agent send <t> <text>\n' ;;
  "agent get") printf '{"result":{"agent":{"agent":"claude","agent_status":"working","interactive_ready":true}}}\n' ;;
  "status --json") echo '{"server":{"running":true}}' ;;
  "workspace list") echo '{"result":{"workspaces":[{"workspace_id":"w9","active_tab_id":"w9:t0"},{"workspace_id":"w5","label":"arm","active_tab_id":"w5:t0"}]}}' ;;
  "pane current") echo '{"result":{"pane":{"pane_id":"w9:p0","workspace_id":"w9"}}}' ;;
  "tab create") echo '{"result":{"tab":{"tab_id":"w5:t1"},"root_pane":{"pane_id":"w5:p9"}}}' ;;
  "pane split") echo '{"result":{"pane":{"tab_id":"w9:t0","pane_id":"w9:p8"}}}' ;;
  *) exit 0 ;;
esac
S
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/bin/claude"
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/bin/nohup"
chmod +x "$T/bin"/*; export PATH="$T/bin:$PATH"

PROJ="$T/project"; git init -q "$PROJ"; echo x >"$PROJ/README.md"; git -C "$PROJ" add README.md; git -C "$PROJ" commit -qm base
REQ="Read and follow the brief for this errand, then forge the stand-in thing in the project, prove it with a command and report what you found."
seat() { (cd "$PROJ" && env -u HERDR_ENV ${OUTSIDE:+YMIR_HERDR_OUTSIDE=$OUTSIDE} timeout 60 bash "$ROOT/bin/agents/eindri-start.sh" "$REQ $1" --main --kind claude --role sindri 2>&1); }

echo "test_dispatch_outside_pane"
: >"$CALLS"
o="$(seat 'from a thread')"; rc=$?
if [ "$rc" = 0 ] && ! printf '%s' "$o" | grep -q 'no herdr session'; then good "outside a pane, a server that answers seats the worker"
else bad "the dispatch failed (exit $rc)" "$o"; fi
grep -q '^tab create.*--workspace w5' "$CALLS" && good "the worker sits in a tab of the arm's workspace" \
  || bad "no tab was created in the arm's workspace" "$(cat "$CALLS")"
grep -q '^pane split' "$CALLS" && bad "a pane was split beside the focused pane" "$(cat "$CALLS")" || good "no pane beside the operator's was split"
grep -q '^pane current' "$CALLS" && bad "the focused pane was asked where to seat" "$(cat "$CALLS")" \
  || good "the operator's focused pane is never asked"

: >"$CALLS"
o="$(OUTSIDE=0 seat 'with outside seats switched off')"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$o" | grep -q 'no herdr session' \
  && good "YMIR_HERDR_OUTSIDE=0 refuses a dispatch from outside a pane, named" || bad "YMIR_HERDR_OUTSIDE=0 was not refused (exit $rc)" "$o"

touch "$T/down"; : >"$CALLS"
o="$(seat 'with the server down')"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$o" | grep -q 'no herdr session' \
  && good "with no server answering, the dispatch is refused, named" || bad "a dead server was not refused (exit $rc)" "$o"
exit "$fail"
