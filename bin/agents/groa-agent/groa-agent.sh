#!/usr/bin/env bash
# groa-agent.sh — Gróa's body on a schedule: the updater, leashed, one per install.
#
#   groa-agent.sh start   # launch in the background
#   groa-agent.sh stop    # stop it
#   groa-agent.sh status  # is it running? last lines of its log
#   groa-agent.sh tick    # one scheduled run: start, wait, stop if it hangs
#   groa-agent.sh check   # same agent, but only looks — changes nothing
#
# The agent is deliberately narrow: exact commands, no commits, no merges, no
# pushes. If a command fails it must stop and say so, not improvise.
#
# GROA_MODE (plan 275 S8b, 2026-11-12):
#   script (the default) — the timer runs bin/agents/groa-update.sh ITSELF. An update is a fixed list of commands
#                          and needs no model. Measured 2026-11-08 → 2026-11-12 on the heart and the dev machine: every
#                          nightly tick printed "Model unavailable: opencode/nemotron-3-ultra-free" and exited 0, so
#                          no machine updated itself for five days and nothing said so.
#   agent                — the old road: a leashed OpenCode model types the commands (GROA_MODEL).
# A failed update exits non-zero and files a dated fault under $YMIR_HOME/state/groa/faults/.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'groa-agent.sh — Gróa'"'"'s body on a schedule: the updater, leashed, one per install.'; exit 0 ;; esac; fi
set -uo pipefail

# The tree Gróa runs from is the tree she installs into: the PIN (what every icon and unit runs), never the
# operator's working tree — a working tree is a person's, and its setup never reached the pin (plan 275, part two).
REPO="${YMIR_REPO:-}"
[ -n "$REPO" ] || { [ -d "${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}/.git" ] && REPO="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"; }
[ -n "$REPO" ] || REPO="$HOME/ymir"
MODE="${GROA_MODE:-script}"

# Rule 07: the home is resolved, never restated.
HOME_DIR="${YMIR_HOME:-}"
if [ -z "$HOME_DIR" ]; then
  for _lib in "$REPO/bin/vault/hoard-lib.sh" "$HOME/ymir/bin/vault/hoard-lib.sh"; do
    [ -r "$_lib" ] && { . "$_lib"; ymir_home_root HOME_DIR 2>/dev/null; break; }
  done
  unset _lib
fi
[ -n "$HOME_DIR" ] || HOME_DIR="$HOME/.local/state"
STATE_DIR="$HOME_DIR/state"
LOG="$STATE_DIR/groa-agent.log"
PIDFILE="$STATE_DIR/groa-agent.pid"
MODEL="${GROA_MODEL:-opencode/nemotron-3-ultra-free}"
TIMEOUT="${GROA_TIMEOUT:-900}"

mkdir -p "$STATE_DIR" 2>/dev/null || { STATE_DIR="$HOME/.local/state/groa-agent"; mkdir -p "$STATE_DIR"; LOG="$STATE_DIR/agent.log"; PIDFILE="$STATE_DIR/agent.pid"; }

common_rules="Hard rules: run only the commands listed. Never commit, never merge, never push, never
rebase, never edit a file by hand, never create a branch. If any command fails, stop immediately,
print the exact error, and do nothing else. Finish with a short report of what happened."

PROMPT_FILE="${GROA_PROMPT:-$HOME/.local/share/groa-agent/prompt.md}"
[ -r "$PROMPT_FILE" ] && common_rules="$(cat "$PROMPT_FILE")"

prompt_run="$common_rules

Working directory: $REPO

1. Run: git fetch --all --prune
2. Run: bin/agents/groa-update.sh --check
3. If and only if it reports updates are available, run: bin/agents/groa-update.sh
4. Run: bin/engine/ymir-migrate.sh status
5. Report: which targets were behind, what was updated, whether migrations are
   needed, and any error text."

prompt_check="$common_rules

Working directory: $REPO

1. Run: git fetch --all --prune
2. Run: bin/agents/groa-update.sh --check
3. Run: bin/gates/checks/ymir-update-check.sh --force
4. Report: is the tree behind? is a newer Ymir on npm? Do not change anything."

running(){ [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }

# ── the record ───────────────────────────────────────────────────────────────
# Gróa does not only log to a file: what she did is written where the house keeps
# its memory — the daily log always, the Runes ledger when she acted or stopped,
# and the well when the tree actually moved.
record_report(){
  local offset="$1" held="${2:-}" segment guard behind updated migrations line
  segment="$(tail -c +$((offset+1)) "$LOG" 2>/dev/null || true)"
  guard="$(printf '%s' "$segment" | sed -n 's/.*GUARD: *//p' | head -1)"
  behind="$(printf '%s' "$segment" | sed -n 's/.*BEHIND: *//p' | head -1)"
  updated="$(printf '%s' "$segment" | sed -n 's/.*UPDATED: *//p' | head -1)"
  migrations="$(printf '%s' "$segment" | sed -n 's/.*MIGRATIONS: *//p' | head -1)"

  # a target left where it stood is a record of its own: the night did not renew it
  if [ -n "$held" ] && [ -x "$REPO/bin/records/daily-log.sh" ]; then
    ( cd "$REPO" && YMIR_HOME="$HOME_DIR" bin/records/daily-log.sh add --actor groa "Gróa held: $held" ) >/dev/null 2>&1 || true
  fi
  [ -z "$held" ] || printf 'Gróa held: %s\n' "$held" >> "$LOG"

  # nothing was behind and nothing moved: no record, no noise
  [ -z "$guard" ] && { [ -z "$behind" ] || [ "$behind" = "none" ]; } &&     { [ -z "$updated" ] || [ "$updated" = "nothing" ]; } && return 0

  if [ -n "$guard" ]; then
    line="Gróa stopped: $guard"
  else
    line="Gróa — behind: ${behind:-?} · updated: ${updated:-?} · migrations: ${migrations:-?}"
  fi

  [ -x "$REPO/bin/records/daily-log.sh" ] &&     ( cd "$REPO" && YMIR_HOME="$HOME_DIR" bin/records/daily-log.sh add --actor groa "$line" ) >/dev/null 2>&1 || true
  printf '%s\n' "$line" >> "$LOG"

  if [ -n "$guard" ]; then
    [ -x "$REPO/bin/records/runes-append.sh" ] &&       ( cd "$REPO" && YMIR_HOME="$HOME_DIR" bin/records/runes-append.sh groa groa.guard --message "$line" ) >/dev/null 2>&1 || true
  else
    [ -x "$REPO/bin/records/runes-append.sh" ] &&       ( cd "$REPO" && YMIR_HOME="$HOME_DIR" bin/records/runes-append.sh groa groa.update --message "$line" ) >/dev/null 2>&1 || true
    case "${updated:-}" in
      ""|nothing) ;;
      *) [ -x "$REPO/bin/records/mimir.sh" ] &&            ( cd "$REPO" && YMIR_HOME="$HOME_DIR" bin/records/mimir.sh observe "$line" --tags groa,update --source groa-agent ) >/dev/null 2>&1 || true ;;
    esac
  fi
}

# a failed nightly run is a dated fault the operator (and Gróa's smith) can find, never a quiet log line
file_fault(){  # <rc> <what>
  local d="$HOME_DIR/state/groa/faults" f
  mkdir -p "$d" 2>/dev/null || return 0
  f="$d/$(date +%Y%m%d-%H%M%S)-nightly-update.md"
  { printf '# The nightly update failed — %s\n\n' "$(date -Is)"
    printf -- '- machine: %s\n- tree: %s\n- mode: %s\n- exit: %s\n- what: %s\n\n' "$(hostname -s)" "$REPO" "$MODE" "$1" "$2"
    printf 'The last lines of `%s`:\n\n```\n' "$LOG"; tail -40 "$LOG" 2>/dev/null; printf '```\n'; } > "$f"
}

# what the updater itself said in this run's part of the log: `exit` (why it did not end 0) or `held` (what it left)
said(){ tail -c +$(($1+1)) "$LOG" 2>/dev/null | sed -n "s/^groa-update: $2[^—]*— //p" | tail -1; }

# run the update (or the agent), then record what it found; the return code is the update's own
run_and_record(){
  local offset rc before after why=""
  offset="$(wc -c < "$LOG" 2>/dev/null || echo 0)"
  if [ "$MODE" = agent ]; then
    ( cd "$REPO" && timeout "$TIMEOUT" opencode run -m "$MODEL" "$PROMPT_TEXT" >> "$LOG" 2>&1 ); rc=$?
    # an agent whose model is gone did nothing: that is a failure, not a pass
    tail -c +$((offset+1)) "$LOG" | grep -q 'Model unavailable' && rc=69
  else
    before="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null)"
    # one remote that does not answer is not the update's end: Gróa fetches her own and names an offline one
    ( cd "$REPO" && git fetch -q --all --prune ) >> "$LOG" 2>&1 || echo "fetch: a remote of $REPO did not answer (above)" >> "$LOG"
    if [ "${GROA_KIND:-run}" = check ]; then
      ( cd "$REPO" && timeout "$TIMEOUT" bash bin/agents/groa-update.sh --check ) >> "$LOG" 2>&1; rc=$?
    else
      ( cd "$REPO" && timeout "$TIMEOUT" bash bin/agents/groa-update.sh ) >> "$LOG" 2>&1; rc=$?
    fi
    after="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null)"
    if [ "$rc" = 0 ]; then
      if [ "$before" = "$after" ]; then echo "UPDATED: nothing" >> "$LOG"; else echo "UPDATED: $before..$after" >> "$LOG"; fi
    else
      why="$(said "$offset" exit)"
      if [ -z "$why" ] && [ "$rc" = 124 ]; then why="stopped at the ${TIMEOUT}s limit of the whole run (GROA_TIMEOUT)"; fi
      [ -n "$why" ] || why="it gave no reason; its last line: $(tail -c +$((offset+1)) "$LOG" | tail -1 | cut -c1-200)"
      echo "GUARD: groa-update.sh exited $rc ($before → $after): $why" >> "$LOG"
    fi
  fi
  [ "$rc" = 0 ] || file_fault "$rc" "$([ "$MODE" = agent ] && echo "the agent run" || echo "bin/agents/groa-update.sh: $why")"
  record_report "$offset" "$(said "$offset" held)"
  return "$rc"
}

case "${1:-}" in
  start|tick|check)
    if running; then echo "already running (pid $(cat "$PIDFILE"))"; exit 0; fi
    prompt="$prompt_run"; [ "${1:-}" = check ] && prompt="$prompt_check"
    PROMPT_TEXT="$prompt"
    kind="${1:-start}"
    {
      if [ "$MODE" = agent ]; then echo "── $(date -Is) $kind with $MODEL ─────────────────────────"
      else echo "── $(date -Is) $kind · groa-update.sh in $REPO ─────────────────────────"; fi
    } >> "$LOG"
    GROA_KIND="$([ "$kind" = check ] && echo check || echo run)" PROMPT_TEXT="$prompt" run_and_record &
    echo $! > "$PIDFILE"
    if [ "$kind" = tick ]; then
      wait "$(cat "$PIDFILE")" 2>/dev/null; trc=$?
      echo "── $(date -Is) tick finished (rc $trc) ─────────────────────" >> "$LOG"
      rm -f "$PIDFILE"
      tail -20 "$LOG"
      exit "$trc"
    else
      echo "started (pid $(cat "$PIDFILE"), model $MODEL, log $LOG)"
    fi
    ;;
  stop)
    if running; then
      pid="$(cat "$PIDFILE")"; kill -TERM "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
      sleep 2; kill -KILL "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null
      echo "stopped (pid $pid)" >> "$LOG"; rm -f "$PIDFILE"
      echo "stopped (pid $pid)"
    else
      echo "not running"; rm -f "$PIDFILE"
    fi
    ;;
  status)
    if running; then echo "running (pid $(cat "$PIDFILE"))"; else echo "not running"; fi
    echo "── last lines ──"; tail -15 "$LOG" 2>/dev/null || echo "(no log yet)"
    ;;
  *)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
