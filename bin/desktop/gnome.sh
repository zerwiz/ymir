#!/usr/bin/env bash
# gnome.sh — the GNOME desktop door on a Wayland seat (Ubuntu; plan 455).
#
# GNOME Wayland gives a client no window list and no focus control (org.gnome.Shell.Eval is off),
# so the verbs that need them refuse by name (exit 3). The verbs that work are real: open, shot,
# notify, monitors (raw), and keyboard/pointer input through ydotool once it is seated.
#
#   gnome.sh doctor                      what works here and what is missing (exit 0)
#   gnome.sh open <file|url>             open with the session's xdg-open
#   gnome.sh shot --out <file>           org.gnome.Shell.Screenshot over the session bus
#   gnome.sh notify "<text>" [--ms N]    org.freedesktop.Notifications (notify-send fallback)
#   gnome.sh monitors                    org.gnome.Mutter.DisplayConfig.GetCurrentState (raw)
#   gnome.sh type <text>                 wl-input.sh type   (ydotool)
#   gnome.sh paste <text>                wl-input.sh paste  (wl-clipboard + ydotool)
#   gnome.sh key <chord>…                wl-input.sh key
#   gnome.sh click <x> <y> [flags]       wl-input.sh click
#   gnome.sh scroll <amount>             wl-input.sh scroll
#   gnome.sh list|windows|find|active|focus|back|workspaces|workspace|move
#                                        refused: GNOME Wayland exposes no client window API
#
# The session environment is resolved by session-env.sh (so the same door works over ssh).
# Exit: 0 ok · 1 a fault · 2 usage · 3 refused · 4 not found

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-env.sh
. "$HERE/session-env.sh"

VERB="${1:-}"; shift || true
say()   { printf 'gnome: %s\n' "$*" >&2; }
usage() { say "$*"; say "help: bin/desktop/gnome.sh --help"; exit 2; }
Q()     { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
print_help() { awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

case "$VERB" in
  -h|--help|help|"") print_help; exit 0 ;;
  -v|-V|--version) printf '1.0.0\n'; exit 0 ;;
esac

gnome_up() {
  session_env_resolve || return 1
  [ "$SESSION_TYPE" = wayland ] || return 1
  [ -n "$SESSION_DBUS" ] || return 1
  command -v gdbus >/dev/null 2>&1 || return 1
  return 0
}
need_gnome() {
  gnome_up && return 0
  say "no GNOME Wayland session answers here — '${1:-this verb}' needs GNOME on Wayland; another desktop brings its own layer"
  exit 3
}
need_gdbus() {
  command -v gdbus >/dev/null 2>&1 || { say "no gdbus here (apt install libglib2.0-bin) — the GNOME session bus needs it"; exit 3; }
}

case "$VERB" in
  doctor)
    shot="missing"; open="missing"; note="missing"; input="missing"
    if gnome_up; then
      command -v gdbus >/dev/null 2>&1 && shot="ok"
    fi
    command -v xdg-open >/dev/null 2>&1 && open="ok"
    if command -v gdbus >/dev/null 2>&1 || command -v notify-send >/dev/null 2>&1; then note="ok"; fi
    if command -v "${YMIR_YDOTOOL:-ydotool}" >/dev/null 2>&1; then input="ok"; fi
    if [ "$SESSION_TYPE" = wayland ] && [ -n "${SESSION_WAYLAND:-}" ]; then st="ok"; else st="missing"; fi
    printf 'gnome-doctor[6]{capability,state,detail}:\n'
    printf '  "session","%s","%s"\n' "$st" "$(Q "${SESSION_TYPE:-none} ${SESSION_WAYLAND:-}" )"
    printf '  "shot","%s","gdbus org.gnome.Shell.Screenshot"\n' "$shot"
    printf '  "open","%s","xdg-open"\n' "$open"
    printf '  "notify","%s","gdbus org.freedesktop.Notifications or notify-send"\n' "$note"
    printf '  "input","%s","ydotool (apt install ydotool; seat /dev/uinput)"\n' "$input"
    printf '  "windows","unsupported","GNOME Wayland exposes no client window list, focus or workspaces"\n'
    exit 0 ;;

  open)
    [ $# -ge 1 ] || usage "open needs a file or URL"
    need_gnome open
    command -v xdg-open >/dev/null 2>&1 || { say "no xdg-open here (apt install xdg-utils)"; exit 3; }
    target="$1"
    setsid xdg-open "$target" >/dev/null 2>&1 < /dev/null &
    printf 'gnome-open[1]{target,method}:\n  "%s","xdg-open"\n' "$(Q "$target")"
    ;;

  shot)
    OUT=""; WIN=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --out) OUT="${2:-}"; shift ;;
        --window) WIN="${2:-}"; shift ;;
        -*) usage "unknown flag $1" ;;
        *) [ -z "$OUT" ] && OUT="$1" || usage "shot takes one --out <file>" ;;
      esac
      shift
    done
    [ -n "$OUT" ] || usage "shot needs --out <file>"
    need_gnome shot; need_gdbus
    [ -z "$WIN" ] || { say "window shots are not exposed on GNOME Wayland — a full-screen shot only"; exit 3; }
    out="$(gdbus call --session --dest org.gnome.Shell.Screenshot --object-path /org/gnome/Shell/Screenshot \
           --method org.gnome.Shell.Screenshot.Screenshot false false "$OUT" 2>&1)" || { say "the screenshot call failed: $out"; exit 1; }
    case "$out" in *true*) ;; *) say "the screenshot call did not succeed: $out"; exit 1 ;; esac
    [ -s "$OUT" ] || { say "the screenshot answered but $OUT is missing or empty"; exit 1; }
    printf 'gnome-shot[1]{out,state}:\n  "%s","taken"\n' "$(Q "$OUT")"
    ;;

  notify)
    MS=5000; TEXT=""
    while [ $# -gt 0 ]; do
      case "$1" in --ms) MS="${2:-5000}"; shift ;; *) TEXT="${TEXT:+$TEXT }$1" ;; esac
      shift
    done
    [ -n "$TEXT" ] || usage 'notify needs the text: gnome.sh notify "<text>"'
    need_gnome notify
    if command -v gdbus >/dev/null 2>&1; then
      gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
        --method org.freedesktop.Notifications.Notify "ymir" 0 "" "Ymir" "$TEXT" "[]" "{}" "$MS" >/dev/null 2>&1 \
        || { say "the notification call failed"; exit 1; }
    elif command -v notify-send >/dev/null 2>&1; then
      notify-send "Ymir" "$TEXT" || { say "notify-send failed"; exit 1; }
    else
      say "no notification road here (gdbus, notify-send)"; exit 3
    fi
    printf 'gnome-notify[1]{state,ms}:\n  "shown",%s\n' "$MS"
    ;;

  monitors)
    need_gnome monitors; need_gdbus
    out="$(gdbus call --session --dest org.gnome.Mutter.DisplayConfig --object-path /org/gnome/Mutter/DisplayConfig \
           --method org.gnome.Mutter.DisplayConfig.GetCurrentState 2>&1)" || { say "DisplayConfig.GetCurrentState failed: $out"; exit 1; }
    printf 'gnome-monitors[1]{raw}:\n  "%s"\n' "$(Q "$out")"
    ;;

  type|paste|key|click|scroll)
    need_gnome "$VERB"
    exec bash "$HERE/wl-input.sh" "$VERB" "$@" ;;

  list|windows|find|active|focus|back|workspaces|workspace|move)
    need_gnome "$VERB"
    say "GNOME Wayland exposes no client window list, focus or workspace control — '$VERB' refused; use open/shot/notify, or Hyprland/X11"
    exit 3 ;;

  *) usage "unknown verb '$VERB'" ;;
esac
