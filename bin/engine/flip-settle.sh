#!/usr/bin/env bash
# flip-settle.sh — a flip's exit list: nothing may keep running the release it replaced.
#
#   bin/engine/flip-settle.sh [--check] [--dry-run]
#
# A release flip moves ONE pointer. Every process and unit that started before it keeps the release it
# started in (a Nornir scheduler loop, a service, a pane's environment). Those are exactly the parts a
# flip does not reach, so the flip is not finished until this door has read them:
#
#   · every process whose working directory, command line, environment or cgroup names a release
#     other than the new pin is listed;
#   · a systemd unit in the register is RESTARTED from the new pin;
#   · a Nornir scheduler loop is STOPPED and one is started from the new pin;
#   · anything else is named, and the door exits non-zero — the flip is red, not quiet.
#
# Desktop windows are the one deliberate exception: an open window keeps the release it started from
# (release.sh's design), so an Electron window is not a leftover. The door judges supervising
# processes — services, loops and the shells that carry a release.
#
# Test seams (never a real process or unit):
#   YMIR_FLIP_SETTLE_TABLE=<file>   rows: pid<TAB>unit<TAB>cwd<TAB>cmdline<TAB>env<TAB>cgroup
#   YMIR_FLIP_SETTLE_NO_RESCAN=1    judge the first scan only (a test's process table does not change)
#
# Exit: 0 nothing stale remains · 1 something stale remains · 2 usage.
set -uo pipefail

SELF="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SELF/../.." && pwd)"
# shellcheck source=bin/engine/release-lib.sh
. "$SELF/release-lib.sh"
# shellcheck source=bin/fleet/ymir-platform.sh
[ -r "$ROOT/bin/fleet/ymir-platform.sh" ] && . "$ROOT/bin/fleet/ymir-platform.sh"
release_config

BASE="${YMIR_RELEASES:-${XDG_DATA_HOME:-$HOME/.local/share}/ymir}"
REL="$BASE/releases"
PIN="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
DRY=0
case "${1:-}" in
  -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --check|--dry-run) DRY=1 ;;
  "") ;;
  *) printf 'error: unknown flag %s\nhelp: bin/engine/flip-settle.sh [--check]\n' "$1" >&2; exit 2 ;;
esac

say() { printf '%s\n' "$*"; }
row() { printf '  "%s","%s","%s","%s"\n' "$1" "$2" "$3" "$4"; }

pin_real="$(readlink -f "$PIN" 2>/dev/null || printf '%s' "$PIN")"
pin_id="${pin_real##*/}"
[ -n "$pin_id" ] || { say 'flip-settle: no pin is configured'; exit 1; }
[ -d "$REL" ] || { say "flip-settle[1]{state,why}:"; row "none" "clean skip" "no release shelf" "$REL is absent"; exit 0; }

# The first release path a piece of text names. Only the shelf is judged: a working tree is a person's
# own checkout, not a release the flip moved.
release_in() {  # <text> → a release id, or empty
  local text="$1" rest n
  case "$text" in *"$REL/"*) ;; *) return 0 ;; esac
  rest="${text#*"$REL/"}"
  n=0
  while [ "$n" -lt "${#rest}" ]; do
    case "${rest:$n:1}" in
      [0-9a-f]) n=$((n + 1)) ;;
      *) break ;;
    esac
  done
  [ "$n" -ge 6 ] && printf '%s' "${rest:0:$n}"
  return 0
}

unit_of() {  # <cgroup text> → the last systemd service unit it names, or empty
  printf '%s' "$1" | grep -oE '[A-Za-z0-9_.@:-]+\.service' 2>/dev/null | tail -1
}

registered_units() {
  local u
  case "${YMIR_FLIP_SETTLE_UNITS:-}" in
    "") ;;
    *) printf '%s\n' "$YMIR_FLIP_SETTLE_UNITS" | tr ' ' '\n'; return 0 ;;
  esac
  [ -x "$ROOT/bin/engine/units.sh" ] || return 0
  YMIR_RUNTIME_DIR="$PIN" bash "$ROOT/bin/engine/units.sh" list --restart 2>/dev/null \
    | grep -E '\.service$' | sort -u
}

scan() {  # rows: pid<TAB>unit<TAB>cwd<TAB>cmd<TAB>env<TAB>cgroup
  if [ -n "${YMIR_FLIP_SETTLE_TABLE:-}" ]; then
    [ -r "$YMIR_FLIP_SETTLE_TABLE" ] && cat "$YMIR_FLIP_SETTLE_TABLE"
    return 0
  fi
  local p pid cwd cmd env cg unit
  for p in /proc/[0-9]*; do
    pid="${p##*/}"
    [ "$pid" = "$$" ] && continue
    [ "$pid" = "1" ] && continue
    cwd="$(readlink "$p/cwd" 2>/dev/null || true)"
    cmd="$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true)"
    [ -n "$cmd" ] || continue
    env="$(tr '\0' '\n' <"$p/environ" 2>/dev/null \
      | grep -E '^(BROKK_(ROOT_OVERRIDE|HOME)|YMIR_RUNTIME_DIR)=' | paste -sd';' - 2>/dev/null || true)"
    cg="$(cat "$p/cgroup" 2>/dev/null | tr '\n' ';' || true)"
    unit="$(unit_of "$cg")"
    printf '%s\x1f%s\x1f%s\x1f%s\x1f%s\x1f%s\n' "$pid" "$unit" "$cwd" "$cmd" "$env" "$cg"
  done
}

is_desktop_window() {  # <cmd> <cgroup>
  local cmd="$1" cg="$2"
  case "$cmd" in
    *electron*|*Electron*|*chrome-sandbox*|*--app=*) return 0 ;;
  esac
  case "$cg" in
    *app-*.scope*) return 0 ;;
  esac
  return 1
}

stale_rows() {  # judge a scan; prints: pid<TAB>kind<TAB>unit<TAB>release<TAB>cmd
  local rows="$1" line pid unit cwd cmd env cg named rel
  printf '%s\n' "$rows" | while IFS=$'\x1f' read -r pid unit cwd cmd env cg; do
    [ -n "$pid" ] || continue
    named=""
    for rel in "$cwd" "$cmd" "$env" "$cg"; do
      named="$(release_in "$rel")"
      [ -n "$named" ] && break
    done
    [ -n "$named" ] || continue
    [ "$named" = "$pin_id" ] && continue
    is_desktop_window "$cmd" "$cg" && continue
    case "$cmd" in
      *nornir-cron-start.sh*) printf '%s\x1fcron\x1f%s\x1f%s\x1f%s\n' "$pid" "${unit:-}" "$named" "$cmd"; continue ;;
    esac
    if [ -n "$unit" ]; then
      printf '%s\x1funit\x1f%s\x1f%s\x1f%s\n' "$pid" "$unit" "$named" "$cmd"
    else
      printf '%s\x1fleft\x1f%s\x1f%s\x1f%s\n' "$pid" "" "$named" "$cmd"
    fi
  done
}

restart_unit() {  # <unit>
  [ "$DRY" = 1 ] && { row "$1" "would-restart" "unit" "from an older release"; return 0; }
  if command -v systemctl >/dev/null 2>&1 && systemctl --user restart "$1" 2>/dev/null; then
    row "$1" "restarted" "unit" "from an older release"
    return 0
  fi
  row "$1" "FAIL" "unit" "systemctl refused the restart"
  return 1
}

restart_cron() {  # <pid>
  if [ "$DRY" = 1 ]; then row "cron($1)" "would-restart" "scheduler loop" "from an older release"; return 0; fi
  kill -TERM "$1" 2>/dev/null || true
  local door="$PIN/bin/time/nornir-cron-start.sh"
  [ -x "$door" ] || door="$ROOT/bin/time/nornir-cron-start.sh"
  if [ -x "$door" ]; then
    ( YMIR_RUNTIME_DIR="$PIN" BROKK_ROOT_OVERRIDE="$PIN" setsid bash "$door" >/dev/null 2>&1 </dev/null & ) 2>/dev/null \
      || ( YMIR_RUNTIME_DIR="$PIN" BROKK_ROOT_OVERRIDE="$PIN" bash "$door" >/dev/null 2>&1 </dev/null & )
    row "cron($1)" "restarted" "scheduler loop" "stopped the old loop and started the pin's"
    return 0
  fi
  row "cron($1)" "FAIL" "scheduler loop" "no nornir-cron-start.sh in the pin"
  return 1
}

units="$(registered_units)"
first="$(scan)"
stale="$(stale_rows "$first")"
n=0
[ -n "$stale" ] && n="$(printf '%s\n' "$stale" | grep -c . || true)"

# Which rows this door cannot handle: a process that is not a registered unit, and a unit the
# register does not own. They are named; the flip is red.
unhandled=""
while IFS=$'\x1f' read -r pid kind unit rel cmd; do
  [ -n "$pid" ] || continue
  case "$kind" in
    left) unhandled="${unhandled}${pid}"$'\n' ;;
    unit) printf '%s\n' "$units" | grep -qxF "$unit" || unhandled="${unhandled}${pid}"$'\n' ;;
  esac
done <<<"$stale"

say "flip-settle[1]{pin,stale,dry}:"
say "  \"$pin_id\",\"$n\",\"$DRY\""
if [ -z "$stale" ]; then
  say "state[1]{verdict,detail}:"
  row "settled" "nothing runs an older release" "ok" "$pin_id"
  exit 0
fi

say "stale[1]{pid,kind,unit,release,action}:"
failed=0
while IFS=$'\x1f' read -r pid kind unit rel cmd; do
  [ -n "$pid" ] || continue
  case "$kind" in
    unit)
      if printf '%s\n' "$units" | grep -qxF "$unit"; then
        printf '  \"%s\",\"unit\",\"%s\",\"%s\",\"restart\"\n' "$pid" "$unit" "$rel"
        restart_unit "$unit" || failed=1
      else
        printf '  \"%s\",\"unit\",\"%s\",\"%s\",\"left: not in the register\"\n' "$pid" "$unit" "$rel"
      fi ;;
    cron)
      printf '  \"%s\",\"cron\",\"%s\",\"%s\",\"restart\"\n' "$pid" "${unit:--}" "$rel"
      restart_cron "$pid" || failed=1 ;;
    *)
      printf '  \"%s\",\"process\",\"%s\",\"%s\",\"left: name it\"\n' "$pid" "${unit:--}" "$rel" ;;
  esac
done <<<"$stale"

# After a real pass, read the table again: a restart that did not take is a leftover.
if [ "$DRY" = 0 ] && [ "${YMIR_FLIP_SETTLE_NO_RESCAN:-0}" != 1 ]; then
  sleep "${YMIR_FLIP_SETTLE_WAIT:-2}"
  left="$(stale_rows "$(scan)")"
else
  left=""
fi

if [ -n "$left" ]; then
  say "left[1]{pid,kind,unit,release}:"
  while IFS=$'\x1f' read -r pid kind unit rel cmd; do
    [ -n "$pid" ] && printf '  \"%s\",\"%s\",\"%s\",\"%s\"\n' "$pid" "$kind" "${unit:--}" "$rel"
  done <<<"$left"
  say "state[1]{verdict,detail}:"
  row "unsettled" "the flip is red: the rows above still run an older release" "exit" "1"
  exit 1
fi

if [ "$DRY" = 1 ]; then
  say "state[1]{verdict,detail}:"
  row "would-settle" "a real pass restarts the register and fails on the rest" "dry" "1"
  exit 1
fi

if [ -n "$unhandled" ] || [ "$failed" = 1 ]; then
  say "state[1]{verdict,detail}:"
  row "unsettled" "the rows marked left, or a restart that failed, still run an older release" "exit" "1"
  exit 1
fi

say "state[1]{verdict,detail}:"
row "settled" "every registered unit and scheduler loop now runs the pin" "ok" "$pin_id"
exit 0
