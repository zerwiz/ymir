#!/usr/bin/env bash
# pi-seat.sh — seat a Pi agent in a VISIBLE herdr pane, optionally on a local
# model. Reusable for Ymir features and users when the stack is running.
#
#   bin/pi/pi-seat.sh                                   # pi + default local model, no task
#   bin/pi/pi-seat.sh --task "design a hero"            # seat, then prompt
#   bin/pi/pi-seat.sh -n sindri -m qwen3.6-35b-q4_k_s --task "..."
#   bin/pi/pi-seat.sh --tab --task "..."               # seat in a new tab
#
# Requires HERDR_ENV=1 (run inside a herdr pane). Splits a pane beside you,
# starts pi with --model <provider>/<id>, and prints the pane + agent name.
# The tab, the pane and the agent are all named eindri:<name> (bin/seat/herdr-names.sh, plan 460).
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="1.0.0"
PROVIDER="${PI_LOCAL_PROVIDER:-}"
MODEL="${PI_LOCAL_MODEL:-}"
NAME="pi-local"; TASK=""; WHERE="--current"; DIR="$PWD"; MAIN=0

case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--name) NAME=${2-}; shift 2 ;;
    -m|--model) MODEL=${2-}; shift 2 ;;
    -p|--provider) PROVIDER=${2-}; shift 2 ;;
    --task) TASK=${2-}; shift 2 ;;
    --dir) DIR=${2-}; shift 2 ;;
    --tab) WHERE="--tab"; shift ;;
    --main) MAIN=1; shift ;;
    *) printf 'error: unknown arg %s\n' "$1" >&2; exit 2 ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }

# THE ONE NAME (plan 460): the tab label, the pane label and the herdr agent are all `eindri:<name>`
# (bin/seat/herdr-names.sh); the bare name still keys the seat dir, the role file and the watch.
. "$SCRIPT_DIR/../seat/herdr-names.sh"
HNAME="$(herdr_name eindri "$NAME")" || exit 2

# Resolve provider + model from the hoard (config/agents.yaml) when the env/flag
# did not name them: the figure's own model first, else the default_model.
if [ -z "$PROVIDER" ] || [ -z "$MODEL" ]; then
  _am="$([ -x "$SCRIPT_DIR/../fleet/agents-config.sh" ] && "$SCRIPT_DIR/../fleet/agents-config.sh" get "$NAME" model 2>/dev/null)"
  [ -n "$_am" ] || _am="$([ -x "$SCRIPT_DIR/../fleet/agents-config.sh" ] && "$SCRIPT_DIR/../fleet/agents-config.sh" default 2>/dev/null)"
  [ -n "$PROVIDER" ] || PROVIDER="${_am%%/*}"
  [ -n "$MODEL" ] || MODEL="${_am#*/}"
fi
[ -n "$PROVIDER" ] && [ -n "$MODEL" ] || {
  printf 'error: no model resolved for %s — set -m/-p or config/agents.yaml in your hoard\n' "$NAME" >&2
  exit 2
}

[ "${HERDR_ENV:-}" = "1" ] || { printf 'error: not inside herdr (HERDR_ENV unset)\nhelp: run this from a herdr pane\n' >&2; exit 1; }
have herdr || { printf 'error: herdr not on PATH\n' >&2; exit 1; }

# Isolation is standard: seat in a Yggdrasil worktree, not the main tree, unless
# the Allfather explicitly asks for main (--main).
if [ "${MAIN:-0}" != 1 ] && [ -x "$SCRIPT_DIR/../forge/yggdrasil.sh" ] && git -C "$PWD" rev-parse --show-toplevel >/dev/null 2>&1; then
  wt="$(git -C "$PWD" rev-parse --show-toplevel)/.yggdrasil/$NAME"
  [ -d "$wt" ] || "$SCRIPT_DIR/../forge/yggdrasil.sh" create "$NAME" >/dev/null 2>&1
  [ -d "$wt" ] && { DIR="$wt"; printf 'pi-seat[1]{isolation,worktree}:\n  "on","%s"\n' "$DIR" >&2; }
fi

# 0. the local-model guard: one local inference at a time per machine.
case "$PROVIDER" in
  *llama*)
    if [ -x "$SCRIPT_DIR/../model/local-model-lock.sh" ] && ! "$SCRIPT_DIR/../model/local-model-lock.sh" check >/dev/null 2>&1; then
      "$SCRIPT_DIR/../model/local-model-lock.sh" check >&2
      printf 'help: a local seat already runs on this machine — wait, or use a remote/online model\n' >&2
      exit 3
    fi
    ;;
esac

# 1. a place to sit — a new tab, or a split beside the caller. The pane gets
# its own state dir, so the seat resolves its own lock AND writes its own
# `.lock-path` pointer (a shared pointer let a seat clobber the primary's, which
# killed supervision).
SEAT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ymir/seats/$NAME"
if [ "$WHERE" = "--tab" ]; then
  PANE="$(herdr tab create --cwd "$DIR" --label "$HNAME" \
    --env "BROKK_MACHINE_STATE_DIR=$SEAT_DIR" --env "BROKK_STATE_OVERRIDE=$SEAT_DIR" 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["result"]["root_pane"]["pane_id"])')"
else
  PANE="$(herdr pane split --current --direction right --cwd "$DIR" \
    --env "BROKK_MACHINE_STATE_DIR=$SEAT_DIR" --env "BROKK_STATE_OVERRIDE=$SEAT_DIR" 2>/dev/null | python3 -c 'import json,sys;print(json.load(sys.stdin)["result"]["pane"]["pane_id"])')"
fi
[ -n "$PANE" ] || { printf 'error: could not create a pane\n' >&2; exit 1; }

# 2. start pi on the chosen model in that pane, with the figure's own file
# loaded. Without --append-system-prompt pi loads only AGENTS.md (which
# describes Brokk) and every seat believes it is Brokk. The chooser speaks
# SHORT roles (kvasir) while the roster file carries the craft
# (kvasir-scout.md), so resolve both shapes.
ROLE_FILE=""
for f in "$SCRIPT_DIR/../.agents/agents/$NAME.md" "$SCRIPT_DIR/../.agents/agents/$NAME"*.md; do
  [ -r "$f" ] && { ROLE_FILE="$f"; break; }
done
PI_ARGS=(-- --model "$PROVIDER/$MODEL")
[ -n "$ROLE_FILE" ] && PI_ARGS+=(--append-system-prompt "$ROLE_FILE")
if ! herdr agent start "$HNAME" --kind pi --pane "$PANE" "${PI_ARGS[@]}" >/dev/null 2>&1; then
  printf 'error: could not start pi in %s\nhelp: the pane must sit at an interactive shell prompt\n' "$PANE" >&2; exit 1
fi
herdr_name_set "$PANE" "$HNAME" || true   # the pane's label too, not only the agent's name

# 3. optional first task.
[ -n "$TASK" ] && . "$SCRIPT_DIR/../agents/msg-origin.sh" 2>/dev/null && TASK="$(msg_stamp "$TASK")"   # the road back (plan 381)
[ -n "$TASK" ] && herdr agent prompt "$HNAME" "$TASK" >/dev/null 2>&1 || true

# 4. arm the handoff (plan 42). A when-source beside the smith files his report
# and wakes Brokk the moment he leaves `working`; without it a seat finishes
# into silence.
# PI_SEAT_NO_WATCH=1 skips it (tests: the watch is armed in the home's real state).
if [ -x "$SCRIPT_DIR/../agents/eindri-watch.sh" ] && [ "${PI_SEAT_NO_WATCH:-0}" != 1 ]; then
  "$SCRIPT_DIR/../agents/eindri-watch.sh" arm "$NAME" "$DIR" >/dev/null 2>&1 \
    && printf 'pi-seat[1]{agent,armed}:\n  "%s","watch-%s"\n' "$NAME" "$NAME" >&2 \
    || printf 'pi-seat[1]{agent,armed}:\n  "%s","failed — wake Brokk by hand"\n' "$NAME" >&2
fi

printf 'pi-seat[1]{agent,pane,provider,model}:\n  "%s","%s","%s","%s"\n' "$HNAME" "$PANE" "$PROVIDER" "$MODEL"
