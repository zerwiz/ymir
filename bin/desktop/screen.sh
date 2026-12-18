#!/usr/bin/env bash
# screen.sh — ONE door to drive the screen on any desktop this house seats (plan 455).
#
#   screen.sh doctor                       the backend here, and what each capability is
#   screen.sh backend                      hyprland | gnome | x11 | none
#   screen.sh windows|list [--json]        every window
#   screen.sh find <query> [--class|--title|--pid]
#   screen.sh active · focus <query> · back
#   screen.sh shot --out <file>            full-screen capture
#   screen.sh type <text>                  type into the focused window (no newline added)
#   screen.sh paste <text> · key <chord> · click <x> <y> [--right] [--double] · scroll <amount>
#   screen.sh open <file|url>              open in the live session
#   screen.sh notify "<text>" [--ms N]     an on-screen notice
#   screen.sh monitors · workspaces · workspace <n> · move <query> --workspace n | --monitor role
#
# The backend is PROBED, never assumed: YMIR_SCREEN_BACKEND=hyprland|gnome|x11|none overrides for
# tests; else Hyprland answers hyprctl; else a Wayland session whose session bus owns org.gnome.Shell
# (GNOME); else an X11 display; else none, and the door refuses (exit 3) naming what it looked for.
#
# Backends: bin/desktop/hypr.sh (Hyprland/Omarchy) · gnome.sh (GNOME Wayland/Ubuntu) ·
# x11.sh (Xorg) · wl-input.sh (Wayland keyboard/pointer through ydotool).
# Exit: the backend's own — 0 ok · 1 a fault · 2 usage · 3 refused · 4 not found/ambiguous.

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-env.sh
. "$HERE/session-env.sh"
VERB="${1:-}"; shift || true
say()   { printf 'screen: %s\n' "$*" >&2; }
usage() { say "$*"; say "help: bin/desktop/screen.sh --help"; exit 2; }
Q()     { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
print_help() { awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

probe_backend() {
  case "${YMIR_SCREEN_BACKEND:-}" in
    hyprland|gnome|x11|none) printf '%s' "$YMIR_SCREEN_BACKEND"; return ;;
  esac
  if ( . "$HERE/display-lib.sh"; display_up ) >/dev/null 2>&1; then printf 'hyprland'; return; fi
  if [ "$SESSION_TYPE" = wayland ] && command -v gdbus >/dev/null 2>&1 \
     && gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.gnome.Shell 2>/dev/null | grep -q true; then
    printf 'gnome'; return
  fi
  if [ -n "$SESSION_DISPLAY" ]; then printf 'x11'; return; fi
  printf 'none'
}

case "$VERB" in
  -h|--help|help|"") print_help; exit 0 ;;
  -v|-V|--version) printf '1.0.0\n'; exit 0 ;;
esac

# Resolve in THIS shell, never only in a probe subshell: the resolved env must reach the backend.
session_env_resolve >/dev/null 2>&1 || true
BACKEND="$(probe_backend)"

if [ "$VERB" = backend ]; then printf '%s\n' "$BACKEND"; exit 0; fi

case "$BACKEND" in
  none)
    say "no supported display here — no Hyprland (hyprctl), no GNOME Wayland session (org.gnome.Shell on the session bus), no X11 display answers"
    exit 3 ;;

  gnome)
    [ "$VERB" = windows ] && VERB=list
    exec bash "$HERE/gnome.sh" "$VERB" "$@" ;;

  x11)
    [ "$VERB" = windows ] && VERB=list
    exec bash "$HERE/x11.sh" "$VERB" "$@" ;;

  hyprland)
    case "$VERB" in
      doctor)
        # shellcheck source=display-lib.sh
        . "$HERE/display-lib.sh"
        grim="missing"; command -v grim >/dev/null 2>&1 && grim="ok"
        printf 'screen-doctor[4]{backend,dialect,version,shot}:\n  "hyprland","%s","%s","%s"\n' \
          "$(display_dialect)" "$(display_version)" "$grim"
        ;;
      list|windows)   exec bash "$HERE/hypr.sh" windows "$@" ;;
      find|active|focus|back|monitors|workspaces|workspace|workspace-active|workspace-free|move|notify)
        exec bash "$HERE/hypr.sh" "$VERB" "$@" ;;
      type)
        [ $# -ge 1 ] || usage 'type needs text: screen.sh type "hello"'
        TEXT="$1"
        addr="$(bash "$HERE/hypr.sh" active 2>/dev/null || true)"
        [ -n "$addr" ] || { say "no focused window — nothing typed"; exit 4; }
        exec bash "$HERE/hypr.sh" type "$addr" "$TEXT" --no-enter --stay ;;
      paste|key|click|scroll) exec bash "$HERE/wl-input.sh" "$VERB" "$@" ;;
      shot)
        OUT=""; WIN=""
        while [ $# -gt 0 ]; do
          case "$1" in --out) OUT="${2:-}"; shift ;; --window) WIN="${2:-}"; shift ;; -*) usage "unknown flag $1" ;;
            *) [ -z "$OUT" ] && OUT="$1" || usage "shot takes one --out <file>" ;; esac
          shift
        done
        [ -n "$OUT" ] || usage "shot needs --out <file>"
        [ -z "$WIN" ] || { say "window shots are not offered here — a full-screen shot only"; exit 3; }
        command -v grim >/dev/null 2>&1 || { say "no screenshot tool here (grim absent) — apt install grim"; exit 3; }
        grim "$OUT" || { say "grim failed"; exit 1; }
        [ -s "$OUT" ] || { say "grim answered but $OUT is missing or empty"; exit 1; }
        printf 'screen-shot[1]{backend,out,state}:\n  "hyprland","%s","taken"\n' "$(Q "$OUT")" ;;
      open)
        [ $# -ge 1 ] || usage "open needs a file or URL"
        command -v xdg-open >/dev/null 2>&1 || { say "no xdg-open here (apt install xdg-utils)"; exit 3; }
        setsid xdg-open "$1" >/dev/null 2>&1 < /dev/null &
        printf 'screen-open[1]{backend,target,method}:\n  "hyprland","%s","xdg-open"\n' "$(Q "$1")" ;;
      *) exec bash "$HERE/hypr.sh" "$VERB" "$@" ;;
    esac ;;

  *) usage "unknown backend '$BACKEND'" ;;
esac
