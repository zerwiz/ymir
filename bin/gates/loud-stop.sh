#!/usr/bin/env bash
# loud-stop.sh — source it after `set -e`: a script that stops on a failed command says where, and the house hears it
# card:
#   id: loud-stop
#   does: make a set -e script name the line and command it stopped on, and notify
#   when: script stops silently; add an ERR trap; loud failure; harden a script
#   run: source bin/gates/loud-stop.sh <name> right after set -e
#   effect: write
#   test: bin/gates/tests/test_script_audit.sh
# end card
# (plan 389, phase 2).
#
#   . "<root>/bin/gates/loud-stop.sh" <name> [<notify-source>]
#
# Under `set -e` an unguarded failure ends a script with no message, no state and no notice, and the next tick runs the
# same doomed step. This installs an ERR trap that does not change control flow — the script still stops exactly where
# it would have — but the stop is loud:
#   - one line on stderr: `<name>: stopped at line <n>: <command> (exit <rc>)`
#   - one notice through the one door, bin/notify/send.sh (severity HIGH, keyed per script and line so a repeating
#     failure is one notice, not a flood), in the background and never able to fail the caller.
#
# Settings (Rule 07): YMIR_LOUD_STOP_NOTIFY=0 keeps the line on stderr only (tests, a manual run).
# `set -E` is turned on so the trap reaches functions and subshells too.

# run, not sourced: answer --help, and refuse anything else (an ERR trap in a shell that exits at once guards nothing)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1-}" in
    -h|--help) sed -n '/^# end card/,/^$/p' "$0" | sed '1d; s/^# \{0,1\}//'; exit 0 ;;
    *) printf 'loud-stop.sh is sourced, not run: . bin/gates/loud-stop.sh <name> [<source>]\n' >&2; exit 2 ;;
  esac
fi
_loud_stop_name="${1:-$(basename "${BASH_SOURCE[1]:-$0}")}"
_loud_stop_source="${2:-cron}"
_loud_stop_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# A flat copy (~/.fleet) has no tree above it: the notice then goes through the pin's door.
[ -x "$_loud_stop_root/bin/notify/send.sh" ] || _loud_stop_root="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
_loud_stop_fired=""

_loud_stop() {
  local rc="$1" line="$2" cmd="$3"
  # once per process: a trap inside a trap, or a function and its caller, is one stop
  [ -n "$_loud_stop_fired" ] && return 0
  _loud_stop_fired=1
  cmd="$(printf '%s' "$cmd" | tr '\n' ' ' | cut -c1-160)"
  printf '%s: stopped at line %s: %s (exit %s)\n' "$_loud_stop_name" "$line" "$cmd" "$rc" >&2
  if [ "${YMIR_LOUD_STOP_NOTIFY:-1}" != 0 ] && [ -x "$_loud_stop_root/bin/notify/send.sh" ]; then
    ( "$_loud_stop_root/bin/notify/send.sh" --source "$_loud_stop_source" --severity HIGH \
        --key "loud-stop:$_loud_stop_name:$line" \
        --message "$_loud_stop_name stopped at line $line: $cmd (exit $rc)" >/dev/null 2>&1 & ) 2>/dev/null || true
  fi
  return 0
}

set -E
trap '_loud_stop "$?" "$LINENO" "$BASH_COMMAND"' ERR
