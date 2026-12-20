#!/usr/bin/env bash
# wl-input.sh — Wayland keyboard and pointer input through ydotool (plan 455).
#
#   wl-input.sh doctor
#   wl-input.sh type <text>             ydotool type (text on stdin through --file -)
#   wl-input.sh paste <text>            wl-copy <text>, then the ctrl+v chord
#   wl-input.sh key <chord>…            ydotool key <chord>… (key names on 0.1.x, keycodes on 1.0.x)
#   wl-input.sh click <x> <y> [--right] [--double]
#   wl-input.sh scroll <amount>         wheel up/down, |amount| times (ydotool 1.0.x only)
#
# ydotool writes to /dev/uinput and talks to a running ydotoold (YDOTOOL_SOCKET). This door never
# installs anything: when it is absent it refuses (exit 3) naming the package and the runbook
# (docs/runbooks/desktop-screen.md). YMIR_YDOTOOL overrides the binary; YMIR_YDOTOOL_DELAY is the
# per-key delay in ms. Ubuntu's ydotool 0.1.8 takes key names and button numbers; 1.0.x takes raw
# keycodes, hex buttons, --absolute and wheel input. This door reads `ydotool help` and speaks each.
#
# Exit: 0 ok · 1 a fault · 2 usage · 3 refused (ydotool or wl-clipboard absent, or 0.1.x cannot scroll)

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-env.sh
. "$HERE/session-env.sh"
VERB="${1:-}"; shift || true
YD="${YMIR_YDOTOOL:-ydotool}"
DELAY="${YMIR_YDOTOOL_DELAY:-12}"
say()   { printf 'wl-input: %s\n' "$*" >&2; }
usage() { say "$*"; say "help: bin/desktop/wl-input.sh --help"; exit 2; }
Q()     { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
print_help() { awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

need_ydotool() {
  command -v "$YD" >/dev/null 2>&1 && return 0
  say "no ydotool here — Wayland input needs it: apt install ydotool, then seat /dev/uinput (docs/runbooks/desktop-screen.md)"
  exit 3
}

ydotool_gen() {  # 0.1 (Ubuntu 0.1.8: key names, numeric buttons) or 1.0.x (keycodes, hex buttons, wheel)
  local out
  out="$("$YD" help 2>&1 || true)"
  case "$out" in
    *recorder*) printf '0.1' ;;
    *) printf '1.0' ;;
  esac
}

ydotool_keycode() {  # <key name> -> Linux input keycode on stdout, or 1
  local k
  k="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$k" in
    ctrl|control) printf 29 ;;
    shift) printf 42 ;;
    alt|option) printf 56 ;;
    super|meta|win|logo|cmd|command) printf 125 ;;
    tab) printf 15 ;; enter|return) printf 28 ;; esc|escape) printf 1 ;;
    space) printf 57 ;; backspace) printf 14 ;; delete|del) printf 111 ;; insert|ins) printf 110 ;;
    home) printf 102 ;; end) printf 107 ;; pageup|pgup) printf 104 ;; pagedown|pgdn) printf 109 ;;
    up) printf 103 ;; down) printf 108 ;; left) printf 105 ;; right) printf 106 ;;
    a) printf 30 ;; b) printf 48 ;; c) printf 46 ;; d) printf 32 ;; e) printf 18 ;; f) printf 33 ;;
    g) printf 34 ;; h) printf 35 ;; i) printf 23 ;; j) printf 36 ;; k) printf 37 ;; l) printf 38 ;;
    m) printf 50 ;; n) printf 49 ;; o) printf 24 ;; p) printf 25 ;; q) printf 16 ;; r) printf 19 ;;
    s) printf 31 ;; t) printf 20 ;; u) printf 22 ;; v) printf 47 ;; w) printf 17 ;; x) printf 45 ;;
    y) printf 21 ;; z) printf 44 ;;
    1) printf 2 ;; 2) printf 3 ;; 3) printf 4 ;; 4) printf 5 ;; 5) printf 6 ;; 6) printf 7 ;;
    7) printf 8 ;; 8) printf 9 ;; 9) printf 10 ;; 0) printf 11 ;;
    f1) printf 59 ;; f2) printf 60 ;; f3) printf 61 ;; f4) printf 62 ;; f5) printf 63 ;; f6) printf 64 ;;
    f7) printf 65 ;; f8) printf 66 ;; f9) printf 67 ;; f10) printf 68 ;; f11) printf 87 ;; f12) printf 88 ;;
    minus|'-') printf 12 ;; equal|'=') printf 13 ;;
    bracketleft|'[') printf 26 ;; bracketright|']') printf 27 ;;
    semicolon|';') printf 39 ;; apostrophe|"'") printf 40 ;; grave|'`') printf 41 ;;
    backslash) printf 43 ;; comma|',') printf 51 ;; period|dot|'.') printf 52 ;; slash|'/') printf 53 ;;
    *) return 1 ;;
  esac
}

ydotool_chord_codes() {  # <chord> -> "<code>:1" then reverse "<code>:0" args, one per line
  local chord="$1" tok c i
  local codes=() toks=() seq=()
  IFS='+' read -r -a toks <<<"$chord"
  for tok in "${toks[@]}"; do
    c="$(ydotool_keycode "$tok")" || return 1
    codes+=("$c")
  done
  [ "${#codes[@]}" -gt 0 ] || return 1
  for ((i = 0; i < ${#codes[@]}; i++)); do seq+=("${codes[$i]}:1"); done
  for ((i = ${#codes[@]} - 1; i >= 0; i--)); do seq+=("${codes[$i]}:0"); done
  printf '%s\n' "${seq[@]}"
}

send_chords() {  # <chord>… on the ydotool generation this seat has
  local gen; gen="$(ydotool_gen)"
  if [ "$gen" = 0.1 ]; then
    "$YD" key "$@"
    return
  fi
  local chord codes_str a ARGS=() codes=()
  for chord in "$@"; do
    codes_str="$(ydotool_chord_codes "$chord")" || {
      say "key chord '$chord' has no ydotool 1.0.x keycode — use key names like a-z, ctrl, shift, alt, tab, enter or F1-F12"
      exit 2
    }
    codes=()
    while IFS= read -r a; do [ -n "$a" ] && codes+=("$a"); done <<<"$codes_str"
    ARGS+=("${codes[@]}")
  done
  "$YD" key "${ARGS[@]}"
}

case "$VERB" in
  -h|--help|help|"") print_help; exit 0 ;;
  -v|-V|--version) printf '1.0.0\n'; exit 0 ;;
esac

session_env_resolve >/dev/null 2>&1 || true

case "$VERB" in
  doctor)
    if command -v "$YD" >/dev/null 2>&1; then y="ok"; else y="missing"; fi
    if command -v wl-copy >/dev/null 2>&1; then c="ok"; else c="missing"; fi
    printf 'wl-input-doctor[2]{tool,state}:\n  "ydotool","%s"\n  "wl-clipboard","%s"\n' "$y" "$c"
    ;;

  type)
    [ $# -ge 1 ] || usage 'type needs text: wl-input.sh type "hello"'
    TEXT="$1"
    need_ydotool
    printf '%s' "$TEXT" | "$YD" type --key-delay "$DELAY" --file - || { say "ydotool type failed"; exit 1; }
    printf 'wl-input-type[1]{chars,state}:\n  %s,"typed"\n' "${#TEXT}"
    ;;

  paste)
    [ $# -ge 1 ] || usage 'paste needs text: wl-input.sh paste "hello"'
    TEXT="$1"
    need_ydotool
    command -v wl-copy >/dev/null 2>&1 || { say "no wl-copy here — paste needs wl-clipboard (apt install wl-clipboard)"; exit 3; }
    printf '%s' "$TEXT" | wl-copy || { say "wl-copy failed"; exit 1; }
    send_chords ctrl+v || { say "ydotool key failed"; exit 1; }
    printf 'wl-input-paste[1]{chars,state}:\n  %s,"pasted"\n' "${#TEXT}"
    ;;

  key)
    [ $# -ge 1 ] || usage "key needs a chord: wl-input.sh key ctrl+v"
    need_ydotool
    send_chords "$@" || { say "ydotool key failed"; exit 1; }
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
    if [ "$(ydotool_gen)" = 0.1 ]; then
      "$YD" mousemove "$X" "$Y" || { say "ydotool mousemove failed"; exit 1; }
      btn=1; [ "$RIGHT" = 1 ] && btn=2
      if [ "$DOUBLE" = 1 ]; then
        "$YD" click "$btn" || { say "ydotool click failed"; exit 1; }
        "$YD" click "$btn" || { say "ydotool click failed"; exit 1; }
      else
        "$YD" click "$btn" || { say "ydotool click failed"; exit 1; }
      fi
    else
      "$YD" mousemove --absolute -- "$X" "$Y" || { say "ydotool mousemove failed"; exit 1; }
      btn=0xC0; [ "$RIGHT" = 1 ] && btn=0xC1
      if [ "$DOUBLE" = 1 ]; then
        "$YD" click --repeat 2 "$btn" || { say "ydotool click failed"; exit 1; }
      else
        "$YD" click "$btn" || { say "ydotool click failed"; exit 1; }
      fi
    fi
    printf 'wl-input-click[1]{x,y,button}:\n  %s,%s,"%s"\n' "$X" "$Y" "$([ "$RIGHT" = 1 ] && echo right || echo left)"
    ;;

  scroll)
    N="${1:-}"; [ -n "$N" ] || usage "scroll needs an amount (positive = up)"
    case "$N" in *[!0-9-]*|""|-) usage "scroll takes a whole number" ;; esac
    need_ydotool
    if [ "$(ydotool_gen)" = 0.1 ]; then
      say "ydotool 0.1.x has no wheel input — scroll needs ydotool 1.0.x (there are no REL_WHEEL keys in 0.1.8), nothing sent"
      exit 3
    fi
    if [ "$N" -gt 0 ]; then DIR=1; COUNT="$N"; else DIR=-1; COUNT="$(( -N ))"; fi
    i=0; while [ "$i" -lt "$COUNT" ]; do
      "$YD" mousemove --wheel -- 0 "$DIR" || { say "ydotool mousemove --wheel failed"; exit 1; }
      i=$((i + 1))
    done
    printf 'wl-input-scroll[1]{amount,state}:\n  %s,"scrolled"\n' "$N"
    ;;

  *) usage "unknown verb '$VERB'" ;;
esac
