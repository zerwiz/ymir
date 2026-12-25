#!/usr/bin/env bash
# termux-desktop.sh — one door, four verbs, for a Termux desktop (Termux:X11 + a proot desktop).
#
# A phone's desktop is raised by one script and lowered by another. Their names disagree on word
# order, and a `desktop` that ignored its arguments raised the desktop on `desktop stop`. This is
# the dispatcher installed as `$PREFIX/bin/desktop` (by termux-desktop-install.sh); it only routes,
# and the two scripts that do the work stay where they are.
#
# Usage:
#   desktop [start] [flags…]     raise the desktop          → start-desktop [flags…]
#   desktop stop [flags…]        lower it                   → desktop-stop [flags…]
#   desktop restart [flags…]     lower, then raise          → desktop-stop; start-desktop [flags…]
#   desktop status [flags…]      report, change nothing     → start-desktop --check [flags…]
#   desktop --check [flags…]     the same as status
#   desktop help                 this text
#   A first word that is a flag (`desktop --no-gpu`) means start with that flag.
#   Any other first word is refused with this text, exit 2: it never starts anything.
#
# Env:
#   YMIR_DESKTOP_START  the raising script   (default $PREFIX/bin/start-desktop)
#   YMIR_DESKTOP_STOP   the lowering script  (default $PREFIX/bin/desktop-stop)
#
# Exit: the routed script's exit · 2 usage · 3 a routed script is missing or would call this door.
#
# card:
#   id: termux-desktop
#   does: route desktop start, stop, restart and status on a Termux phone to the scripts that raise and lower it
#   when: desktop stop starts the desktop; phone desktop; termux desktop verbs; start-desktop; desktop-stop; termux-x11 xfce
#   run: desktop [start|stop|restart|status] [flags]
#   effect: write
#   test: bin/host/tests/test_termux_desktop.sh
#   markers: 0 failed
#   reason: no door routed the phone's desktop verbs; the two Termux scripts named the verbs in opposite word orders
# end card
set -u

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
START="${YMIR_DESKTOP_START:-$PREFIX/bin/start-desktop}"
STOP="${YMIR_DESKTOP_STOP:-$PREFIX/bin/desktop-stop}"
ME="$(basename "$0")"

usage() { sed -n '9,18p' "$0" | sed 's/^# \{0,1\}//'; }

real() { readlink -f -- "$1" 2>/dev/null || printf '%s\n' "$1"; }

need() { # need <script> — present, and not this door under another name (a loop)
  if [ ! -f "$1" ]; then
    printf '%s: %s is missing; nothing was started or stopped\n' "$ME" "$1" >&2
    exit 3
  fi
  if [ "$(real "$1")" = "$(real "$0")" ]; then
    printf '%s: %s points back at this door; refusing to loop\n' "$ME" "$1" >&2
    exit 3
  fi
}

run() { need "$1"; local s="$1"; shift; bash "$s" "$@"; }

verb="${1-start}"
case "$verb" in
  start)            shift; run "$START" "$@" ;;
  -h|--help|help)   usage; exit 0 ;;
  -*)               case "$verb" in
                      --check|--status) shift; run "$START" --check "$@" ;;
                      *)                run "$START" "$@" ;;
                    esac ;;
  stop)             shift; run "$STOP" "$@" ;;
  status|check)     shift; run "$START" --check "$@" ;;
  restart)          shift
                    need "$START"; need "$STOP"
                    bash "$STOP"; rc=$?
                    [ "$rc" -eq 0 ] || printf '%s: stop exited %s; raising anyway\n' "$ME" "$rc" >&2
                    run "$START" "$@" ;;
  *)                printf '%s: unknown verb: %s\n\n' "$ME" "$verb" >&2; usage >&2; exit 2 ;;
esac
