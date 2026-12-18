#!/usr/bin/env bash
# wl-input.sh — Wayland keyboard and pointer input through ydotool (plan 455).
#
#   wl-input.sh doctor
#   wl-input.sh type <text>             ydotool type -- <text>
#   wl-input.sh paste <text>            wl-copy <text>, then ydotool key ctrl+v
#   wl-input.sh key <chord>…            ydotool key <chord>…
#   wl-input.sh click <x> <y> [--right] [--double]
#   wl-input.sh scroll <amount>         ydotool click 4 (up) or 5 (down), |amount| times
#
# ydotool writes to /dev/uinput and talks to a running ydotoold (YDOTOOL_SOCKET). This door never
# installs anything: when it is absent it refuses (exit 3) naming the package and the runbook
# (docs/runbooks/desktop-screen.md). YMIR_YDOTOOL overrides the binary; YMIR_YDOTOOL_DELAY is the
# per-key delay in ms.
#
# Exit: 0 ok · 1 a fault · 2 usage · 3 refused (ydotool or wl-clipboard absent)

set -u
VERB="${1:-}"; shift || true
YD="${YMIR_YDOTOOL:-ydotool}"
DELAY="${YMIR_YDOTOOL_DELAY:-12}"
say()   { printf 'wl-input: %s\n' "$*" >&2; }
usage() { say "$*"; say "help: bin/desktop/wl-input.sh --help"; exit 2; }
Q()     { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }

need_ydotool() {
  command -v "$YD" >/dev/null 2>&1 && return 0
  say "no ydotool here — Wayland input needs it: apt install ydotool, then seat /dev/uinput (docs/runbooks/desktop-screen.md)"
  exit 3
}

case "$VERB" in
  -h|--help|help|"") sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  doctor)
    if command -v "$YD" >/dev/null 2>&1; then y="ok"; else y="missing"; fi
    if command -v wl-copy >/dev/null 2>&1; then c="ok"; else c="missing"; fi
    printf 'wl-input-doctor[2]{tool,state}:\n  "ydotool","%s"\n  "wl-clipboard","%s"\n' "$y" "$c"
    ;;

  type)
    [ $# -ge 1 ] || usage 'type needs text: wl-input.sh type "hello"'
    TEXT="$1"
    need_ydotool
    "$YD" type --delay "$DELAY" -- "$TEXT" || { say "ydotool type failed"; exit 1; }
    printf 'wl-input-type[1]{chars,state}:\n  %s,"typed"\n' "${#TEXT}"
    ;;

  paste)
    [ $# -ge 1 ] || usage 'paste needs text: wl-input.sh paste "hello"'
    TEXT="$1"
    need_ydotool
    command -v wl-copy >/dev/null 2>&1 || { say "no wl-copy here — paste needs wl-clipboard (apt install wl-clipboard)"; exit 3; }
    printf '%s' "$TEXT" | wl-copy || { say "wl-copy failed"; exit 1; }
    "$YD" key ctrl+v || { say "ydotool key failed"; exit 1; }
    printf 'wl-input-paste[1]{chars,state}:\n  %s,"pasted"\n' "${#TEXT}"
    ;;

  key)
    [ $# -ge 1 ] || usage "key needs a chord: wl-input.sh key ctrl+v"
    need_ydotool
    "$YD" key "$@" || { say "ydotool key failed"; exit 1; }
    printf 'wl-input-key[1]{chords,state}:\n  %s,"sent"\n' "$#"
    ;;

  click)
    X=""; Y=""; RIGHT=0; DOUBLE=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --right) RIGHT=1 ;; --double) DOUBLE=1 ;;
        -*) usage "unknown flag $1" ;;
        *) if [ -z "$X" ]; then X="$1"; elif [ -z "$Y" ]; then Y="$1"; else usage "click takes x and y only"; fi ;;
      esac
      shift
    done
    [ -n "$X" ] && [ -n "$Y" ] || usage "click needs x and y: wl-input.sh click 400 300"
    case "$X$Y" in *[!0-9]*) usage "click takes whole numbers for x and y" ;; esac
    need_ydotool
    "$YD" mousemove --absolute "$X" "$Y" || { say "ydotool mousemove failed"; exit 1; }
    CODE=0xC0; [ "$RIGHT" = 1 ] && CODE=0xC1
    if [ "$DOUBLE" = 1 ]; then "$YD" click --repeat 2 "$CODE" || { say "ydotool click failed"; exit 1; }
    else "$YD" click "$CODE" || { say "ydotool click failed"; exit 1; }; fi
    printf 'wl-input-click[1]{x,y,button}:\n  %s,%s,"%s"\n' "$X" "$Y" "$([ "$RIGHT" = 1 ] && echo right || echo left)"
    ;;

  scroll)
    N="${1:-}"; [ -n "$N" ] || usage "scroll needs an amount (positive = up)"
    case "$N" in *[!0-9-]*|""|-) usage "scroll takes a whole number" ;; esac
    need_ydotool
    if [ "$N" -gt 0 ]; then CODE=4; COUNT="$N"; else CODE=5; COUNT="$(( -N ))"; fi
    i=0; while [ "$i" -lt "$COUNT" ]; do "$YD" click "$CODE" || { say "ydotool click failed"; exit 1; }; i=$((i + 1)); done
    printf 'wl-input-scroll[1]{amount,state}:\n  %s,"scrolled"\n' "$N"
    ;;

  *) usage "unknown verb '$VERB'" ;;
esac
