#!/usr/bin/env bash
# x11.sh — the X11 desktop door on an Ubuntu (or any) Xorg seat (plan 455).
#
# Uses only what Ubuntu's apt carries: xdotool (windows, input), xclip (clipboard), wmctrl (desktops),
# maim or ImageMagick's import (screenshot), xrandr (monitors), notify-send. A missing binary is a
# refusal that names the package (exit 3), never a silent no-op.
#
#   x11.sh doctor                       what works here and what is missing (exit 0)
#   x11.sh list [--json]                every window (id, title)
#   x11.sh find <query> [--title|--class|--pid]
#   x11.sh active                       the focused window id
#   x11.sh focus <query> [--title|--class|--pid]  activate a window (a numeric id also works)
#   x11.sh back                         focus what had focus before the last focus/type
#   x11.sh shot --out <file> [--window <id>]
#   x11.sh type <text>                  xdotool type into the focused window
#   x11.sh paste <text>                 xclip clipboard, then ctrl+v
#   x11.sh key <chord>…                 xdotool key --clearmodifiers <chord>
#   x11.sh click <x> <y> [--right] [--double]
#   x11.sh scroll <amount>              click 4 (up) or 5 (down), |amount| times
#   x11.sh open <file|url>              xdg-open
#   x11.sh notify "<text>" [--ms N]     notify-send
#   x11.sh monitors                     xrandr connected outputs
#   x11.sh workspaces                   wmctrl -d
#   x11.sh workspace <n>                wmctrl -s <n>
#   x11.sh move <query> [--title|--class|--pid] --workspace <n>  wmctrl -i -r <id> -t <n>
#
# Exit: 0 ok · 1 a fault · 2 usage · 3 refused (no DISPLAY, or the tool is missing) · 4 not found

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-env.sh
. "$HERE/session-env.sh"
VERB="${1:-}"; shift || true
say()   { printf 'x11: %s\n' "$*" >&2; }
usage() { say "$*"; say "help: bin/desktop/x11.sh --help"; exit 2; }
Q()     { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
print_help() { awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

case "$VERB" in
  -h|--help|help|"") print_help; exit 0 ;;
  -v|-V|--version) printf '1.0.0\n'; exit 0 ;;
esac

session_env_resolve >/dev/null 2>&1 || true
STATE="${YMIR_X11_STATE:-${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/ymir/x11-focus-back}"

need_x11() {
  [ -n "${DISPLAY:-}" ] && return 0
  say "no DISPLAY here — '${1:-this verb}' needs an X11 session (an Xorg login, or XWayland with an X11 app)"
  exit 3
}
need() {  # <binary> <apt package>
  command -v "$1" >/dev/null 2>&1 && return 0
  say "$1 is not installed here — apt install $2"
  exit 3
}
remember_focus() {
  local cur; cur="$(xdotool getactivewindow 2>/dev/null || true)"
  [ -n "$cur" ] || return 0
  mkdir -p "$(dirname "$STATE")" 2>/dev/null && printf '%s\n' "$cur" >"$STATE"
}
x11_resolve() {  # <query> <id|title|class|pid> -> one window id on stdout, or exit 4
  local q="$1" kind="${2:-title}" ids="" n=0
  if [ "$kind" = id ]; then printf '%s' "$q"; return 0; fi
  case "$kind" in
    pid) ids="$(xdotool search --pid "$q" 2>/dev/null || true)" ;;
    class) ids="$(xdotool search --class "$q" 2>/dev/null || true)" ;;
    *) ids="$(xdotool search --name "$q" 2>/dev/null || true)" ;;
  esac
  ids="$(printf '%s\n' "$ids" | sed '/^[[:space:]]*$/d')"
  [ -n "$ids" ] && n="$(printf '%s\n' "$ids" | wc -l | tr -d ' ')"
  [ "$n" -gt 0 ] || { say "no window matches '$q'"; exit 4; }
  if [ "$n" -gt 1 ]; then
    say "several windows match '$q': $(printf '%s\n' "$ids" | tr '\n' ' ' | sed 's/ $//')"
    exit 4
  fi
  printf '%s' "$ids"
}

case "$VERB" in
  doctor)
    d="missing"; [ -n "${DISPLAY:-}" ] && d="ok"
    st() { command -v "$1" >/dev/null 2>&1 && echo ok || echo missing; }
    shotm="missing"; command -v maim >/dev/null 2>&1 && shotm="ok"
    command -v import >/dev/null 2>&1 && shotm="ok"
    printf 'x11-doctor[8]{capability,state,detail}:\n'
    printf '  "display","%s","%s"\n' "$d" "$(Q "${DISPLAY:-}")"
    printf '  "windows","%s","xdotool (apt install xdotool)"\n' "$(st xdotool)"
    printf '  "input","%s","xdotool (apt install xdotool)"\n' "$(st xdotool)"
    printf '  "clipboard","%s","xclip (apt install xclip)"\n' "$(st xclip)"
    printf '  "shot","%s","maim or ImageMagick import"\n' "$shotm"
    printf '  "notify","%s","notify-send (apt install libnotify-bin)"\n' "$(st notify-send)"
    printf '  "monitors","%s","xrandr (apt install x11-xserver-utils)"\n' "$(st xrandr)"
    printf '  "workspaces","%s","wmctrl (apt install wmctrl)"\n' "$(st wmctrl)"
    exit 0 ;;

  list|windows)
    need_x11 list; need xdotool xdotool
    if [ "${1:-}" = --json ]; then
      xdotool search --onlyvisible --name '.*' 2>/dev/null | while read -r id; do
        printf '{"id":"%s","title":"%s"}\n' "$id" "$(xdotool getwindowname "$id" 2>/dev/null | sed 's/\\/\\\\/g; s/"/\\"/g')"
      done | python3 -c 'import json,sys; print(json.dumps([json.loads(l) for l in sys.stdin if l.strip()]))'
      exit 0
    fi
    ids="$(xdotool search --onlyvisible --name '.*' 2>/dev/null || true)"
    n=0; [ -n "$ids" ] && n="$(printf '%s\n' "$ids" | wc -l | tr -d ' ')"
    printf 'x11-windows[%s]{id,title}:\n' "$n"
    for id in $ids; do
      printf '  "%s","%s"\n' "$id" "$(Q "$(xdotool getwindowname "$id" 2>/dev/null || true)")"
    done ;;

  find)
    need_x11 find; need xdotool xdotool
    QY=""; KIND=title
    while [ $# -gt 0 ]; do
      case "$1" in --title) KIND=title ;; --class) KIND=class ;; --pid) KIND=pid ;; -*) usage "unknown flag $1" ;; *) [ -z "$QY" ] && QY="$1" || usage "find takes one query" ;; esac
      shift
    done
    [ -n "$QY" ] || usage "find needs a query"
    case "$KIND" in
      pid) ids="$(xdotool search --pid "$QY" 2>/dev/null || true)" ;;
      class) ids="$(xdotool search --class "$QY" 2>/dev/null || true)" ;;
      *) ids="$(xdotool search --name "$QY" 2>/dev/null || true)" ;;
    esac
    [ -n "$ids" ] || { say "no window matches '$QY'"; exit 4; }
    printf '%s\n' "$ids" ;;

  active)
    need_x11 active; need xdotool xdotool
    id="$(xdotool getactivewindow 2>/dev/null || true)"
    [ -n "$id" ] || { say "no focused window answers"; exit 4; }
    printf '%s\n' "$id" ;;

  focus)
    need_x11 focus; need xdotool xdotool
    QY=""; KIND=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --title) KIND=title ;; --class) KIND=class ;; --pid) KIND=pid ;;
        -*) usage "unknown flag $1" ;;
        *) [ -z "$QY" ] && QY="$1" || usage "focus takes one window query" ;;
      esac
      shift
    done
    [ -n "$QY" ] || usage "focus needs a query: x11.sh focus firefox"
    if [ -z "$KIND" ]; then case "$QY" in *[!0-9]*) KIND=title ;; *) KIND=id ;; esac; fi
    id="$(x11_resolve "$QY" "$KIND")" || exit 4
    remember_focus
    xdotool windowactivate --sync "$id" 2>/dev/null || { say "focus did not land on $QY ($id)"; exit 4; }
    printf 'x11-focus[1]{id,state}:\n  "%s","focused"\n' "$id" ;;

  back)
    need_x11 back
    [ -r "$STATE" ] || { say "nothing to give focus back to — no focus has run"; exit 4; }
    id="$(head -1 "$STATE")"; [ -n "$id" ] || { say "the remembered focus is empty"; exit 4; }
    need xdotool xdotool
    xdotool windowactivate --sync "$id" 2>/dev/null || { say "the window that had focus ($id) is gone"; exit 4; }
    printf 'x11-back[1]{id,state}:\n  "%s","focused"\n' "$id" ;;

  shot)
    OUT=""; WIN=""
    while [ $# -gt 0 ]; do
      case "$1" in --out) OUT="${2:-}"; shift ;; --window) WIN="${2:-}"; shift ;; -*) usage "unknown flag $1" ;; *) [ -z "$OUT" ] && OUT="$1" || usage "shot takes one --out <file>" ;; esac
      shift
    done
    [ -n "$OUT" ] || usage "shot needs --out <file>"
    need_x11 shot
    if command -v maim >/dev/null 2>&1; then
      if [ -n "$WIN" ]; then maim -i "$WIN" "$OUT" || { say "maim failed"; exit 1; }
      else maim "$OUT" || { say "maim failed"; exit 1; }; fi
    elif command -v import >/dev/null 2>&1; then
      if [ -n "$WIN" ]; then import -window "$WIN" "$OUT" || { say "import failed"; exit 1; }
      else import -window root "$OUT" || { say "import failed"; exit 1; }; fi
    else
      say "no screenshot tool here (maim, ImageMagick import) — apt install maim"; exit 3
    fi
    [ -s "$OUT" ] || { say "the shot answered but $OUT is missing or empty"; exit 1; }
    printf 'x11-shot[1]{out,state}:\n  "%s","taken"\n' "$(Q "$OUT")" ;;

  type)
    need_x11 type; need xdotool xdotool
    [ $# -ge 1 ] || usage 'type needs text: x11.sh type "hello"'
    xdotool type --delay "${YMIR_X11_TYPE_DELAY:-12}" -- "$1" || { say "xdotool type failed"; exit 1; }
    printf 'x11-type[1]{chars,state}:\n  %s,"typed"\n' "${#1}" ;;

  paste)
    need_x11 paste; need xdotool xdotool; need xclip xclip
    [ $# -ge 1 ] || usage 'paste needs text: x11.sh paste "hello"'
    printf '%s' "$1" | xclip -selection clipboard || { say "xclip failed"; exit 1; }
    xdotool key --clearmodifiers ctrl+v || { say "xdotool key failed"; exit 1; }
    printf 'x11-paste[1]{chars,state}:\n  %s,"pasted"\n' "${#1}" ;;

  key)
    need_x11 key; need xdotool xdotool
    [ $# -ge 1 ] || usage "key needs a chord: x11.sh key ctrl+v"
    xdotool key --clearmodifiers "$@" || { say "xdotool key failed"; exit 1; }
    printf 'x11-key[1]{chords,state}:\n  %s,"sent"\n' "$#" ;;

  click)
    need_x11 click; need xdotool xdotool
    X=""; Y=""; RIGHT=0; DOUBLE=0
    while [ $# -gt 0 ]; do
      case "$1" in --right) RIGHT=1 ;; --double) DOUBLE=1 ;; -*) usage "unknown flag $1" ;;
        *) if [ -z "$X" ]; then X="$1"; elif [ -z "$Y" ]; then Y="$1"; else usage "click takes x y only"; fi ;; esac
      shift
    done
    [ -n "$X" ] && [ -n "$Y" ] || usage "click needs x and y"
    case "$X$Y" in *[!0-9]*) usage "click takes whole numbers for x and y" ;; esac
    btn=1; [ "$RIGHT" = 1 ] && btn=3
    xdotool mousemove --sync "$X" "$Y" || { say "xdotool mousemove failed"; exit 1; }
    if [ "$DOUBLE" = 1 ]; then xdotool click --repeat 2 --delay 80 "$btn" || { say "xdotool click failed"; exit 1; }
    else xdotool click "$btn" || { say "xdotool click failed"; exit 1; }; fi
    printf 'x11-click[1]{x,y,button}:\n  %s,%s,"%s"\n' "$X" "$Y" "$([ "$RIGHT" = 1 ] && echo right || echo left)" ;;

  scroll)
    need_x11 scroll; need xdotool xdotool
    N="${1:-}"; [ -n "$N" ] || usage "scroll needs an amount (positive = up)"
    case "$N" in *[!0-9-]*|""|-) usage "scroll takes a whole number" ;; esac
    if [ "$N" -gt 0 ]; then btn=4; count="$N"; else btn=5; count="$(( -N ))"; fi
    i=0; while [ "$i" -lt "$count" ]; do xdotool click "$btn" || { say "xdotool click failed"; exit 1; }; i=$((i + 1)); done
    printf 'x11-scroll[1]{amount,state}:\n  %s,"scrolled"\n' "$N" ;;

  open)
    need_x11 open
    [ $# -ge 1 ] || usage "open needs a file or URL"
    need xdg-open xdg-utils
    setsid xdg-open "$1" >/dev/null 2>&1 < /dev/null &
    printf 'x11-open[1]{target,method}:\n  "%s","xdg-open"\n' "$(Q "$1")" ;;

  notify)
    MS=5000; TEXT=""
    while [ $# -gt 0 ]; do case "$1" in --ms) MS="${2:-5000}"; shift ;; *) TEXT="${TEXT:+$TEXT }$1" ;; esac; shift; done
    [ -n "$TEXT" ] || usage 'notify needs the text'
    need_x11 notify; need notify-send libnotify-bin
    notify-send -t "$MS" "Ymir" "$TEXT" || { say "notify-send failed"; exit 1; }
    printf 'x11-notify[1]{state,ms}:\n  "shown",%s\n' "$MS" ;;

  monitors)
    need_x11 monitors; need xrandr x11-xserver-utils
    xrandr --query 2>/dev/null | sed -n 's/^\([A-Za-z0-9._-]*\) connected.* \([0-9][0-9]*x[0-9][0-9]*\).*/\1 \2/p' | {
      rows="$(cat)"; n=0; [ -n "$rows" ] && n="$(printf '%s\n' "$rows" | wc -l | tr -d ' ')"
      printf 'x11-monitors[%s]{name,resolution}:\n' "$n"
      while read -r nm res; do [ -n "$nm" ] && printf '  "%s","%s"\n' "$nm" "$res"; done <<<"$rows"
    } ;;

  workspaces)
    need_x11 workspaces; need wmctrl wmctrl
    wmctrl -d 2>/dev/null | python3 -c '
import sys
rows=[]
for l in sys.stdin:
    p=l.split()
    if len(p)>=9: rows.append((p[0], "1" if "*" in p else "0", p[-1]))
print("x11-workspaces[%d]{n,active,name}:" % len(rows))
for n,a,name in rows: print("  \"%s\",%s,\"%s\"" % (n,a,name.replace("\"","\\\"")))
' ;;

  workspace)
    need_x11 workspace; need wmctrl wmctrl
    [ $# -ge 1 ] || usage "workspace needs a number"
    wmctrl -s "$1" || { say "wmctrl refused to switch to workspace $1"; exit 1; }
    printf 'x11-workspace[1]{workspace,state}:\n  "%s","switched"\n' "$1" ;;

  move)
    need_x11 move; need xdotool xdotool; need wmctrl wmctrl
    MQ=""; KIND=""; WS=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --workspace) WS="${2:-}"; shift ;;
        --title) KIND=title ;; --class) KIND=class ;; --pid) KIND=pid ;;
        -*) usage "unknown flag $1" ;;
        *) [ -z "$MQ" ] && MQ="$1" || usage "move takes one window query" ;;
      esac
      shift
    done
    [ -n "$MQ" ] && [ -n "$WS" ] || usage "move needs a window query and --workspace <n>"
    case "$WS" in *[!0-9]*) usage "workspace takes a whole number" ;; esac
    if [ -z "$KIND" ]; then case "$MQ" in *[!0-9]*) KIND=title ;; *) KIND=id ;; esac; fi
    id="$(x11_resolve "$MQ" "$KIND")" || exit 4
    wmctrl -i -r "$id" -t "$WS" || { say "wmctrl refused to move '$MQ' ($id)"; exit 1; }
    printf 'x11-move[1]{query,workspace}:\n  "%s","%s"\n' "$(Q "$MQ")" "$WS" ;;

  *) usage "unknown verb '$VERB'" ;;
esac
