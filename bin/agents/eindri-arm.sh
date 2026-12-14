#!/usr/bin/env bash
# eindri-arm.sh — the Eindri's own arm (plan 42, the automation law).
#
# Every errand is ARMED: a watcher cycle beside the worker that IS the handoff
# trigger. The arm polls the task's state and, on the signals that matter,
# performs the close hook — it does not wait for a coordinator to remember.
#
#   completion : the worker (pid recorded in state/<id>.arm) exits, or the
#                worker writes state/<id>.done → the arm files the result,
#                marks the backlog, queues Forseti's verdict, carves a rune.
#   steer      : a message in data/<id>/inbox/ → ack to the worker's pane log
#                (steering does not wait for the worker to look up).
#   timeout    : TTL (default 24h) or the coordinator disarms
#                (state/<id>.arm removed) → the arm retires.
#
# Usage:   eindri-arm.sh <id> [--ttl SECONDS] [--poll SECONDS] [--quiet] [--once]
#          eindri-arm.sh --help | --version
# Env:     BROKK_HOME / BROKK_DATA_OVERRIDE / BROKK_STATE_OVERRIDE (siblings)
# Exit:    0 retired/handled, 1 error, 2 usage.
#
# A BLOCKING DOOR MUST ANSWER BEFORE IT BLOCKS (2026-11-18). This script was run as
# `eindri-arm.sh --help` by a hand that wanted its usage; there was no `--help`, so the
# flag became an ID, an arm named `--help` was claimed, and the `while :` loop held the
# caller's turn for the full 24-hour TTL — a session lost to a question. Two laws follow,
# and they are the reason `--once` exists:
#   - a flag is never an id: an unknown `-…` argument is a usage error, exit 2;
#   - the help and the version answer and exit, before any arm is claimed.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
BROKK_HOME="${BROKK_HOME:-${BROKK_ROOT_OVERRIDE:-$ROOT}}"
# THE RECORDS ARE THE OPERATOR'S, NOT THE CODE TREE'S (2026-11-15). data/ lives in the home's hoard
# (<home>/hodd/data), and a code root has none of its own — deriving it from BROKK_HOME is how the
# heart came to read a repo's empty data/ while the rosters sat in the home. One resolver, as everywhere.
DATA="${BROKK_DATA_OVERRIDE:-}"
if [ -z "$DATA" ]; then
  if ! declare -f hoard_data_dir >/dev/null 2>&1; then
    for _hl in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$ROOT/bin/vault/hoard-lib.sh"; do
      [ -r "$_hl" ] && { . "$_hl"; break; }
    done
    unset _hl
  fi
  declare -f hoard_data_dir >/dev/null 2>&1 && hoard_data_dir DATA 2>/dev/null
  [ -n "${DATA:-}" ] || DATA="$BROKK_HOME/data"
fi
STATE="${BROKK_STATE_OVERRIDE:-}"
# The errands' STATE is the home's too (2026-12-14), as einherjar-spawn.sh writes it: run from the pin, BROKK_HOME is
# the release and its state/ a frozen scratch. Override → the home's state (bin/vault/hoard-lib.sh) → the tree's.
if [ -z "$STATE" ] && declare -f hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE 2>/dev/null || STATE=""; fi
STATE="${STATE:-$BROKK_HOME/state}"

# THE ARM WRITES ITS OWN PANE (2026-11-16). Until today NOTHING wrote state/.arm.pane: the file was
# written by hand on 9 November (the fix note of the 9th says so), and three doors read it for a week
# — aiming turns at a pane that died with the 04:00 reboot. The arm holder IS in a pane and herdr tells
# it which; so the arm records it at start, atomically, and only when it actually knows one. A ghost
# can then never outlive the seat that wrote it.
if [ -n "${HERDR_PANE_ID:-}" ] && [ -d "${STATE:-.}" ]; then
  if printf '%s\n' "$HERDR_PANE_ID" >"$STATE/.arm.pane.new" 2>/dev/null; then
    mv -f "$STATE/.arm.pane.new" "$STATE/.arm.pane" 2>/dev/null || true
  fi
fi

VERSION="1.1.0"
case "${1-}" in
  -h|--help)
    sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'
    exit 0 ;;
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
esac

ID="${1-}"
[ -n "$ID" ] || { echo "error: task-id required (eindri-arm.sh <id>)" >&2; echo "help: eindri-arm.sh --help" >&2; exit 2; }
case "$ID" in
  -*)
    printf 'error: not an id: %s (a flag can never name an errand)\nhelp: eindri-arm.sh --help\n' "$ID" >&2
    exit 2 ;;
esac
TTL=86400
POLL=5
QUIET=0
ONCE=0
shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --ttl) TTL="${2-}"; shift 2 ;;
    --poll) POLL="${2-}"; shift 2 ;;
    --quiet) QUIET=1; shift ;;
    --once) ONCE=1; shift ;;          # one cycle, then exit — for a caller that must not block
    -h|--help) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    *)
      printf 'error: unknown flag %s\nhelp: eindri-arm.sh <id> [--ttl S] [--poll S] [--quiet] [--once]\n' "$1" >&2
      exit 2 ;;
  esac
done

say() { [ "$QUIET" = 1 ] || printf '%s\n' "$*"; }
# plan 255 · S3: the close hand's answer is no longer swallowed. A refusal prints
# one line; a seat kept three sweeps running raises a `check:` line into the wake
# queue — an actionable line, never a bare count.
seat_reap_visible() {  # <id>
  local id=$1 out n
  [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ] || return 0
  out="$(BROKK_HOME="$BROKK_HOME" BROKK_STATE_OVERRIDE="$STATE" "$SCRIPT_DIR/../seat/seat-reap.sh" "$id" 2>&1)" || true
  case "$out" in
    *refused*|*"no herdr workspace"*|*"needs-decision"*)
      say "arm: seat close refused for $id — $(printf '%s' "$out" | tail -1 | sed 's/^ *//')"
      n="$(cat "$STATE/$id.seat-kept" 2>/dev/null || true)"
      case "$n" in ''|*[!0-9]*) n=0 ;; esac
      n=$((n+1)); printf '%s' "$n" >"$STATE/$id.seat-kept"
      if [ "$n" -ge 3 ]; then
        printf 'check: seat %s kept %s sweeps running — %s\n' "$id" "$n" "$(printf '%s' "$out" | tail -1 | sed 's/^ *//')" >>"$STATE/.wake-queue"
      fi
      ;;
  esac
  return 0
}
ARM="$STATE/$ID.arm"
DONE_MARK="$STATE/$ID.done"
INBOX="$DATA/$ID/inbox"

pid_of() {
  [ -f "$ARM" ] || return 1
  awk -F= '$1=="pid"{print $2}' "$ARM" 2>/dev/null | tail -1
}
alive() { kill -0 "$1" 2>/dev/null; }

if [ ! -s "$ARM" ]; then
  # first touch: the arm claims the task (the dispatcher's child); record pid
  mkdir -p "$STATE" "$DATA"
  printf 'pid=%s\ntask=%s\nclaimed=%s\n' "$$" "$ID" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$ARM"
  say "arm: claimed task $ID (pid $$)"
fi

start=$(date +%s)
HANDOFF_WAIT=600   # after the worker is done, hold the arm until Brokk's handoff ack (the review verdict)
close_fired=0
while :; do
  now=$(date +%s)
  touch "$STATE/$ID.beat"    # the beat: Brokk sees the arm is alive and watching
  if [ $((now - start)) -gt "$TTL" ]; then
    say "arm: ttl reached for $ID — retiring WITHOUT handoff (coordinator escalation: the work is not with Brokk)"
    rm -f "$ARM"
    exit 1
  fi
  [ -f "$ARM" ] || { say "arm: disarmed ($ID)"; exit 0; }

  # handoff DELIVERED? the review verdict exists = Brokk has the work
  if [ -f "$STATE/$ID.review" ]; then
    # THE ARM RETIRES, AND THE SEAT GOES WITH IT. A verdict is a handoff ack: the
    # work is Brokk's and the pane will never be typed into again. The door refuses
    # a live agent, so a worker still standing keeps its seat, and `state/<id>.
    # seat-closed` only keeps this call from repeating — it is never a retirement
    # trigger (the arm holds until the VERDICT, not until the seat is tidy).
    if [ ! -f "$STATE/$ID.seat-closed" ] && [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
      seat_reap_visible "$ID"
    fi
    say "arm: handoff delivered for $ID (review verdict present) — retiring"
    rm -f "$ARM"
    exit 0
  fi

  # completion (the worker wrote its done marker, or its pid is gone)
  closed=0
  if [ -f "$DONE_MARK" ]; then closed=1
  else
    p=$(pid_of)
    if [ -n "$p" ] && [ "$p" != "$$" ] && ! alive "$p"; then closed=1; fi
  fi
  if [ "$closed" = 1 ] && [ "$close_fired" = 0 ]; then
    close_fired=1
    say "arm: close hook for $ID (worker done) — holding until Brokk's handoff ack"
    # The worker's own process is gone; if the pane holds only a bare shell, the
    # workspace can go NOW and the handoff needs no pane (it lives in state/).
    if [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
      seat_reap_visible "$ID"
    fi
    if [ -x "$SCRIPT_DIR/eindri-dispatch.sh" ]; then
      BROKK_HOME="$BROKK_HOME" BROKK_DATA_OVERRIDE="$DATA" BROKK_STATE_OVERRIDE="$STATE" \
        "$SCRIPT_DIR/eindri-dispatch.sh" close "$ID" --verdict pass --note "auto-closed by the arm" \
        >/dev/null 2>&1 || say "arm: close hook failed for $ID"
    fi
    # the arm HANDS OFF (mkdir the ack path for the coordinator) and keeps
    # watching: it retires only when state/<id>.review exists (Brokk received)
    mkdir -p "$DATA/$ID"
    printf 'delivered=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$DATA/$ID/handoff"
    continue
  fi
  # a dead worker whose close already fired but no verdict yet: hold, do not
  # retire — work is done, handoff is pending (the Allfather's law).
  if [ "$close_fired" = 1 ] && [ $((now - start)) -gt "$HANDOFF_WAIT" ]; then
    say "arm: $ID worker done, handoff still pending after ${HANDOFF_WAIT}s — STILL HOLDING (coordinator, wake up)"
    start=$now   # reset the watchdog; never drop armed work
  fi

  # steer: a message in the inbox is ack'd to the worker's pane log
  if [ -d "$INBOX" ] && ls "$INBOX"/* >/dev/null 2>&1; then
    for m in "$INBOX"/*; do
      [ -f "$m" ] || continue
      say "arm: ack $ID ← $(basename "$m") ($(wc -l < "$m") lines)"
      rm -f "$m"
    done
  fi

  # answer: a Brokk answer for the worker is notified into the arm log
  if [ -d "$DATA/$ID/answers" ] && ls "$DATA/$ID/answers"/*.md >/dev/null 2>&1; then
    if [ ! -f "$STATE/$ID.answers-seen" ]; then
      say "arm: answer delivered for $ID — see data/$ID/answers/"
      touch "$STATE/$ID.answers-seen"
    fi
  else
    rm -f "$STATE/$ID.answers-seen" 2>/dev/null
  fi

  if [ "$ONCE" = 1 ]; then
    say "arm: one cycle for $ID done (--once) — the arm stays claimed in $ARM"
    exit 0
  fi
  sleep "$POLL"
done