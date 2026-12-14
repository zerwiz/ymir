#!/usr/bin/env bash
# governor.sh — the fleet's governor: no machine is killed by too many workers (plan 419 part 7).
#
# Before a worker or a heavy job (--heavy: a build, a test suite, a model load) starts, it reads this machine's room (bin/fleet/room.sh) and, when a task is
# named, the claims ledger (bin/agents/claim.sh). A machine without the measured headroom (free cores, CPU and GPU
# heat, memory, swap, GPU memory) HOLDS new work and names a machine that has room. The number of workers is shown
# and never holds a machine.
#
#   bin/fleet/governor.sh check [--heavy] [--json]            may a worker (or a heavy job) start here?
#   bin/fleet/governor.sh start <task key> [--task "<words>"] [--project <id>] [--repo <owner/repo>]
#                                          [--branch <name>] [--heavy]
#       the one command a Cloudroom thread (or any agent) runs before it takes work: the room check, then
#       `claim.sh take` of the task (task:<slug>, pr:…, plan:…, branch:…). A task another agent holds is refused.
#   bin/fleet/governor.sh chill [thaw]                        one pass on RUNNING work: pause the youngest heavy
#       worker of a strained machine, resume it when it cools (bin/fleet/chill.py; the governor-chill timer)
#   bin/fleet/governor.sh chill forget <errand> [<worktree>]  a closed errand: kill what was paused of it
#   bin/fleet/governor.sh log [--n 20]                        the governor's last verdicts and acts on this machine
#
# The limits and the verdict are written once, in bin/fleet/room.py. YMIR_GOVERNOR=off skips the check for one
# command (the skip is printed and logged, never silent).
#
# Exit: 0 go · 1 the task is held by another agent · 3 the machine holds (overloaded or full) · 4 not measured
#       (the caller goes on, warned) · 2 usage.

# card:
#   id: fleet-governor
#   name: Vörðr of the room
#   does: hold new work on a machine without measured headroom, name one with room, and pause heavy workers on a strained one
#   when: before a worker starts; may I start an agent here; machine overloaded; chill the machine down; fleet control; Cloudroom thread start check
#   run: bin/fleet/governor.sh start task:<slug> --task "<words>"
#   effect: read, write, network
#   test: bin/fleet/tests/test_room_governor.sh
#   reason: builder-budget.sh only counts herdr builders and is not consulted by any start road; this is the one gate eindri-start, heavy-slot and Cloudroom threads all call
# end card
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
STATE=""; hoard_state_dir STATE 2>/dev/null || STATE="${XDG_STATE_HOME:-$HOME/.local/state}/ymir"
LOG="$STATE/governor.log"

log_line() {  # <verdict> <kind> <detail> — append-only, one line a verdict
  mkdir -p "$STATE" 2>/dev/null || return 0
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(hostname -s)" "$1" "$2" "$3" >>"$LOG" 2>/dev/null || true
}

check() {  # [--heavy] [--json] → prints the verdict, returns room.py's exit
  local kind=worker out rc
  case " $* " in *" --heavy "*) kind=heavy ;; esac
  if [ "${YMIR_GOVERNOR:-on}" = off ]; then
    echo "governor: skipped (YMIR_GOVERNOR=off) — nothing was judged" >&2
    log_line skipped "$kind" "YMIR_GOVERNOR=off by ${YMIR_SEAT:-$USER}"
    return 0
  fi
  out="$(python3 -I "$ROOT/bin/fleet/room.py" "$HOME_DIR" check "$@")"; rc=$?
  printf '%s\n' "$out"
  case "$rc" in
    3) log_line hold "$kind" "$(printf '%s\n' "$out" | sed -n 's/^hold,//p' | paste -sd';' -)" ;;
    4) log_line unknown "$kind" "not measured" ;;
  esac
  return "$rc"
}

verb="${1:-}"; shift || true
case "$verb" in
  -h|--help|"") sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; [ -n "$verb" ] && exit 0; exit 2 ;;
  check) check "$@"; exit $? ;;
  chill) exec python3 -I "$ROOT/bin/fleet/chill.py" "$HOME_DIR" "$STATE" "$@" ;;
  log)
    n=20; [ "${1:-}" = --n ] && n="${2:-20}"
    [ -f "$LOG" ] || { echo "governor: no verdict logged on this machine yet"; exit 0; }
    tail -n "$n" "$LOG"; exit 0 ;;
  start)
    key="${1:-}"; shift || true
    [ -n "$key" ] && [ "${key#-}" = "$key" ] || { echo "governor: start needs a task key (task:<slug> | pr:<o>/<r>#<n> | plan:<n>.<step> | branch:<o>/<r>:<name>)" >&2; exit 2; }
    heavy=(); fields=()
    while [ $# -gt 0 ]; do
      case "$1" in
        --heavy) heavy=(--heavy); shift ;;
        --task|--project|--repo|--branch|--agent) fields+=(--field "${1#--}=${2-}"); shift 2 ;;
        *) echo "governor: unknown flag $1" >&2; exit 2 ;;
      esac
    done
    check "${heavy[@]}"; rc=$?
    if [ "$rc" = 3 ]; then
      echo "governor: REFUSED — this machine holds new work (the reasons above); start it where there is room, or wait" >&2
      exit 3
    fi
    [ "$rc" = 4 ] && echo "governor: the room could not be measured — going on, warned" >&2
    bash "$ROOT/bin/agents/claim.sh" take "$key" "${fields[@]}"; crc=$?
    [ "$crc" = 1 ] && echo "governor: REFUSED — another agent holds $key; do not start a second one" >&2
    exit "$crc" ;;
  *) echo "governor: unknown verb $verb (check | start | chill | log)" >&2; exit 2 ;;
esac
