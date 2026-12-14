#!/usr/bin/env bash
# reply-back.sh — Claude Code `Stop` hook: a turn started by a stamped message answers its sender.
# All the judgement lives in bin/agents/reply.sh (who is owed, once, never a reply). This only finds the house and
# hands it the hook's payload. It returns at once and the door waits, detached, for the harness's verdict: when
# another Stop hook refuses the stop, nothing is sent and nothing is marked answered. It never blocks a stop.
#
# FULLY detached (measured 2026-12-04): a reader of `claude -p` waiting for end-of-file waited 140 s, because the slow
# door kept the stdout/stderr it inherited from the hook. The payload now goes through a file, the door runs in its own
# session with stdin /dev/null and stdout/stderr in the hook log, and no inherited descriptor survives.
input="$(cat 2>/dev/null)"
for root in "${YMIR_ROOT:-}" "$HOME/ymir-runtime" "$HOME/ymir"; do
  [ -n "$root" ] && [ -r "$root/bin/agents/reply.sh" ] || continue
  state="${YMIR_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}"
  mkdir -p "$state" 2>/dev/null
  payload="$(mktemp "$state/.reply-back.XXXXXX" 2>/dev/null)" || break
  printf '%s' "$input" >"$payload"
  # THE PANE IS PROVED HERE, while the harness is still our ancestor: detached below, the door cannot prove it
  # and a wake owed an answer (an agent's, Rödd's) was never answered.
  pane="$(timeout 20 bash -c '. "$1/bin/agents/msg-origin.sh" && _pane_of_self' _ "$root" </dev/null 2>/dev/null)"
  [ -z "$pane" ] || export YMIR_REPLY_PANE="$pane"
  run='timeout 140 bash "$1/bin/agents/reply.sh" --claude-stop <"$2" >>"$3" 2>&1; rm -f "$2"'
  if command -v setsid >/dev/null 2>&1; then
    ( setsid bash -c "$run" _ "$root" "$payload" "$state/hook.log" </dev/null >/dev/null 2>&1 & )
  else
    ( nohup bash -c "$run" _ "$root" "$payload" "$state/hook.log" </dev/null >/dev/null 2>&1 & )
  fi
  # stdout stays empty: Claude reads a Stop hook's stdout as a directive
  break
done
exit 0
