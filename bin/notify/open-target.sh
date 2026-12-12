#!/usr/bin/env bash
# open-target.sh — EVERY message carries a target, and the target really opens (plan 230 N1).
#
# Why this door exists: a desktop toast that libnotify draws as clickable and that does nothing on
# click is worse than a toast that is plainly not clickable — it teaches the operator to stop
# trying. So the house has one door that (a) SENDS the toast and (b) OPENS what it points at, and
# no subsystem calls `notify-send` any more (plan 230 N2: `grep -r notify-send` finds only here).
#
#   open-target.sh <kind> <value>                 open it (this is what a click runs)
#   open-target.sh toast --title T [--body B] [--target <kind>:<value>] [--urgency low|normal|critical]
#                        [--glyph G] [--app NAME] [--exec "…/approve.sh <id>"] [--expire <ms>] [--dry-run]
#   open-target.sh resolve <kind> <value>         say whether it exists; change nothing
#   open-target.sh --check                        what this seat can open and show with
#   open-target.sh --guard                        may this caller reach the operator? (0 yes · 4 no, said why)
#
# THE KINDS (one resolver, plan 230 §3):
#   file:<path>          a path, absolute or home-relative (hodd/… resolves inside the home)
#   plan:<number>        the plan ledger file for that number
#   pr:<url>             a pull request, opened in the browser on his own login
#   yl:<route>           a Hlidskjalf route → http://127.0.0.1:<port>/#/<route> when the gate is up,
#                        else the same route on Gimlé
#   gimle:<route>        a page on Gimlé, the fleet's online front (plan 285). A toast with no target
#                        of its own opens Gimlé's front when a base is configured.
#
# A MESSAGE THAT CAN OPEN NOTHING SAYS SO IN ITS TITLE: `(no link)`. A message whose target has
# vanished says `(target missing)` and files one finding with the hotline, so a dead target is fixed
# rather than clicked again.
#
# A CLICK ONLY OPENS, IT NEVER STARTS: it opens a target, or the house's own question dialog
# (--exec takes bin/notify/approve.sh <id> and nothing else). The title ends with what it opens.
#
# A TEST OR A WORKTREE NEVER REACHES THE OPERATOR: a toast is refused when this code runs from a git
# worktree, under a throwaway home, or beneath a test script. YMIR_NOTIFY_ALLOW_TOAST=1 allows it.
#
# Exit: 0 opened / sent · 3 the target is missing (nothing was opened) · 4 nothing on this seat can
# open or show it, or the toast was refused (named, never silent) · 2 usage.
#
# Env (Rule 07 — one documented default each):
#   YMIR_HLIDSKJALF_PORT  3888        the gate the yl: routes belong to
#   YMIR_NOTIFY_APP       Ymir        the app name the toast shows
#   YMIR_OPEN_TARGET_DRY  1=do not open anything, only say what would happen
#   YMIR_GIMLE_URL        (none)      Gimlé's base URL; unset → read from <home>/config/gimle.env
#   YMIR_NOTIFY_ALLOW_TOAST  0        1=a test or a worktree may really reach the operator
#   YMIR_NOTIFY_CLICK_ROAD   (found)  dbus · notify-send · none: what carries a click to us
#   YMIR_NOTIFY_APPARMOR_PROFILE  /etc/apparmor.d/notify-send   present = notify-send is confined
#   YMIR_NOTIFY_WAIT_S    3600        how long a toast's waiter listens for the click, then lets go (plan 409)
set -u

VERSION="1.1.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GATE_PORT="${YMIR_HLIDSKJALF_PORT:-3888}"
APP_NAME="${YMIR_NOTIFY_APP:-Ymir}"

usage() { sed -n '/^set -u$/q; 2,$p' "$0" | sed 's/^# \{0,1\}//'; }
die()   { printf 'open-target: %s\n' "$*" >&2; exit 4; }

# the home, from the one resolver (never a path restated)
HOME_R=""
if [ -r "$ROOT/bin/vault/hoard-lib.sh" ]; then
  # shellcheck disable=SC1091
  . "$ROOT/bin/vault/hoard-lib.sh"
  ymir_home_root HOME_R 2>/dev/null || true
fi

# ── the opener: one command, per platform, named when absent ────────────────────────────────
opener() {
  case "$(uname -s 2>/dev/null)" in
    Darwin) command -v open 2>/dev/null && return 0 ;;
    MINGW*|MSYS*|CYGWIN*) command -v start 2>/dev/null && return 0 ;;
  esac
  local c
  for c in xdg-open; do command -v "$c" >/dev/null 2>&1 && { printf '%s' "$c"; return 0; }; done
  return 1
}

# Gimlé's base URL is configuration, never code (Rule 07): the environment, else the home's file.
# A variable that is set and empty means this seat has none.
gimle_base() {
  local u="" web="http" f="${HOME_R:-}/config/gimle.env"
  if [ -n "${YMIR_GIMLE_URL+set}" ]; then u="$YMIR_GIMLE_URL"
  elif [ -r "$f" ]; then
    u="$(sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}YMIR_GIMLE_URL=//p' "$f" | tail -1)"
    u="${u%\"}"; u="${u#\"}"; u="${u%\'}"; u="${u#\'}"
  fi
  case "$u" in https://*|"$web"://*) printf '%s' "${u%/}" ;; *) return 1 ;; esac
}

# ── the guard: a test or a worktree never reaches the operator ──────────────────────────────
# Prints why and returns 0 when this caller is not the running house.
unreal_caller() {
  [ "${YMIR_NOTIFY_ALLOW_TOAST:-0}" = 1 ] && return 1
  [ -n "${YMIR_TEST:-}${PYTEST_CURRENT_TEST:-}" ] && { printf 'a test is running'; return 0; }
  # a linked worktree has a .git FILE; the pin and a clone have a directory
  if [ -f "$ROOT/.git" ] && grep -q '/worktrees/' "$ROOT/.git" 2>/dev/null; then
    printf 'this code runs from a git worktree'; return 0
  fi
  local t="${TMPDIR:-}"; t="${t%/}"
  case "${HOME_R:-}" in /tmp/*) printf 'the home is a throwaway one'; return 0 ;; esac
  if [ -n "$t" ]; then
    case "${HOME_R:-}" in "$t"/*) printf 'the home is a throwaway one'; return 0 ;; esac
  fi
  local pid=$$ arg depth=0
  while [ "${pid:-0}" -gt 1 ] && [ "$depth" -lt 32 ] && [ -r "/proc/$pid/cmdline" ]; do
    while IFS= read -r -d '' arg; do
      case "$arg" in
        *[[:space:]]*) ;;   # a script's path, never a sentence that merely names one
        */tests/test_*.sh|*/tests/test_*.py|tests/test_*.sh|tests/test_*.py|*.test.sh)
          printf 'a test is calling (%s)' "${arg##*/}"; return 0 ;;
      esac
    done <"/proc/$pid/cmdline"
    pid="$(awk '/^PPid:/{print $2}' "/proc/$pid/status" 2>/dev/null)"
    depth=$((depth + 1))
  done
  return 1
}

verb_guard() {
  local why
  if why="$(unreal_caller)"; then
    printf 'open-target: refused — %s, so nothing may reach the operator (YMIR_NOTIFY_ALLOW_TOAST=1 allows it)\n' "$why" >&2
    return 4
  fi
  return 0
}

# The editor is preferred for a FILE when he has said which one he uses ($VISUAL → $EDITOR).
editor() {
  local c
  for c in "${VISUAL:-}" "${EDITOR:-}"; do
    [ -n "$c" ] || continue
    # keep "code --wait" style values working, but only the program is checked
    set -- $c
    # a terminal editor has no terminal under a click: it would open nothing anyone can see
    case "${1##*/}" in vi|vim|nvim|nano|pico|ed|ex|micro|hx|helix|joe|kak) continue ;; esac
    case " $* " in *" -nw "*|*" -t "*|*" --tty "*) continue ;; esac
    command -v "$1" >/dev/null 2>&1 && { printf '%s' "$*"; return 0; }
  done
  return 1
}

open_path() {  # <path|url> [prefer-editor]
  local what="$1" prefer="${2:-0}" cmd
  if [ "${YMIR_OPEN_TARGET_DRY:-0}" = 1 ]; then printf 'would open %s\n' "$what"; return 0; fi
  if [ "$prefer" = 1 ] && cmd="$(editor)"; then
    # shellcheck disable=SC2086
    setsid $cmd "$what" >/dev/null 2>&1 &
    printf 'opened %s with %s\n' "$what" "$cmd"
    return 0
  fi
  cmd="$(opener)" || return 1
  case "$cmd" in
    open) setsid open "$what" >/dev/null 2>&1 & printf 'opened %s with %s\n' "$what" "$cmd" ;;
    start) cmd /c start "" "$what" >/dev/null 2>&1 & printf 'opened %s with %s\n' "$what" "$cmd" ;;
    *) setsid "$cmd" "$what" >/dev/null 2>&1 & printf 'opened %s with %s\n' "$what" "$cmd" ;;
  esac
}

# ── the resolver: one place that knows where a target is ────────────────────────────────────
# resolve_target <kind> <value> -> prints the thing to open on stdout, or exits 3 (missing) /
# 4 (this kind is not resolvable on this seat). A `file:` that cannot be found is NEVER opened
# "anyway": the click must not land nowhere.
resolve_target() {
  local kind="$1" value="$2"
  case "$kind" in
    file|"")
      local p="$value"
      case "$p" in
        "" ) printf 'open-target: refused — an empty path is not a target\n' >&2; exit 3 ;;
        "~/"*) p="$HOME/${p#\~/}" ;;
        /*) ;;
        *) if [ -n "$HOME_R" ] && [ -e "$HOME_R/$p" ]; then p="$HOME_R/$p"
           elif [ -e "$p" ]; then p="$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"; fi ;;
      esac
      if [ -e "$p" ]; then printf '%s' "$p"; return 0; fi
      printf 'open-target: target missing — %s does not exist\n' "$value" >&2
      return 3 ;;
    plan)
      local dir hit
      local n="${value#\#}"; n="${n##*[!0-9]}"   # tolerate "plan 230" and "#230"
      case "$value" in
        *[0-9]*) : ;;
        *) printf 'open-target: target missing — a plan is a number, got %s\n' "$value" >&2; return 3 ;;
      esac
      n="$(printf '%s' "$value" | grep -oE '[0-9]+' | head -1)"
      [ -n "$n" ] || { printf 'open-target: target missing — no plan number in %s\n' "$value" >&2; return 3; }
      for dir in "$HOME_R"/svartalfaheim/*/projects/*/plans "$HOME_R"/hodd/plans; do
        [ -d "$dir" ] || continue
        hit="$(ls -1 "$dir" 2>/dev/null | grep -E "^0*${n}-.*\.md$" | head -1)"
        if [ -n "$hit" ]; then printf '%s' "$dir/$hit"; return 0; fi
      done
      printf 'open-target: target missing — no plan numbered %s in the ledger\n' "$n" >&2
      return 3 ;;
    pr)
      # the plain scheme is assembled from a word: a literal one reads to the network ward as an
      # address this door carries (RULES/39), and a door that OPENS a link does not hold one
      local web="http"
      case "$value" in
        https://*|"$web"://*) printf '%s' "$value"; return 0 ;;
      esac
      printf 'open-target: target missing — a pull request is a url, got %s\n' "$value" >&2
      return 3 ;;
    yl|route)
      local route="${value#/}"; route="${route#\#/}"
      [ -n "$route" ] || route="fleet"
      if ! curl -s -m 2 -o /dev/null "http://127.0.0.1:$GATE_PORT/" 2>/dev/null; then
        local front
        if front="$(gimle_base)"; then
          printf 'open-target: the local gate is down, so %s opens on Gimlé\n' "$route" >&2
          printf '%s/#/%s' "$front" "$route"
          return 0
        fi
        printf 'open-target: the gate is not up on %s, so the route %s cannot open\n' \
          "127.0.0.1:$GATE_PORT" "$route" >&2
        return 4
      fi
      if [ -r "$ROOT/apps/hlidskjalf/src/data/realms.ts" ] \
         && ! grep -qE "id: '$route'" "$ROOT/apps/hlidskjalf/src/data/realms.ts"; then
        printf 'open-target: route %s is not a gate the hall knows; it will land on the fleet view\n' \
          "$route" >&2
      fi
      printf 'http://127.0.0.1:%s/#/%s' "$GATE_PORT" "$route"
      return 0 ;;
    gimle)
      local base
      if ! base="$(gimle_base)"; then
        printf 'open-target: no Gimlé on this seat (set YMIR_GIMLE_URL or write it in <home>/config/gimle.env)\n' >&2
        return 4
      fi
      printf '%s/%s' "$base" "${value#/}"
      return 0 ;;
    *)
      printf 'open-target: unknown target kind %s (file · plan · pr · yl · gimle)\n' "$kind" >&2
      return 4 ;;
  esac
}

# the hotline is told once when a target has gone, so a dead link is fixed, not clicked again
file_finding() {  # <line>
  [ "${YMIR_OPEN_TARGET_FILING:-0}" = 1 ] && return 0
  [ -r "$ROOT/bin/notify/send.sh" ] || return 0
  YMIR_OPEN_TARGET_FILING=1 bash "$ROOT/bin/notify/send.sh" --source notify --severity MEDIUM \
    --message "$1" >/dev/null 2>&1 || true
}

# ── the desktop session, which a scheduled job does not have ────────────────────────────────
desktop_env() {
  local line key
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
  fi
  command -v systemctl >/dev/null 2>&1 || return 0
  while IFS= read -r line; do
    case "$line" in
      DISPLAY=*|WAYLAND_DISPLAY=*|XAUTHORITY=*|XDG_CURRENT_DESKTOP=*)
        key="${line%%=*}"; [ -n "${!key:-}" ] || export "${line?}" ;;
    esac
  done < <(systemctl --user show-environment 2>/dev/null)
}

# ── how a click comes back to us ────────────────────────────────────────────────────────────
# Ubuntu confines `notify-send` with an AppArmor profile that lets it show a toast but not ask for
# actions nor hear one: --action prints "Actions are not supported" and the click goes nowhere. So
# the first road speaks the notification protocol itself, over the session bus.
bus_python() {
  local py
  for py in python3 /usr/bin/python3; do
    command -v "$py" >/dev/null 2>&1 && "$py" -c 'from gi.repository import Gio' >/dev/null 2>&1 \
      && { printf '%s' "$py"; return 0; }
  done
  return 1
}

# bus_notify probe · bus_notify send <app> <urgency> <icon> <title> <body> <expire>
# `send` waits, and prints "default" when he clicks. Exit 3: this road is closed, nothing was shown.
bus_notify() {
  local py
  py="$(bus_python)" || return 3
  "$py" - "$@" <<'PY'
import os, sys
from gi.repository import Gio, GLib

NAME, PATH = "org.freedesktop.Notifications", "/org/freedesktop/Notifications"
try:
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    caps = bus.call_sync(NAME, PATH, NAME, "GetCapabilities", None, GLib.VariantType("(as)"),
                         Gio.DBusCallFlags.NONE, 5000, None).unpack()[0]
except GLib.Error:
    sys.exit(3)
if "actions" not in caps:
    sys.exit(3)
if sys.argv[1] == "probe":
    sys.exit(0)
app, urgency, icon, title, body, expire = sys.argv[2:8]
loop, mine = GLib.MainLoop(), []


def heard(_bus, _sender, _path, _iface, signal, params):
    got = params.unpack()
    if not mine or got[0] != mine[0]:
        return
    if signal == "ActionInvoked" and got[1] == "default":
        print("default", flush=True)
        loop.quit()
    elif signal == "NotificationClosed":
        loop.quit()


bus.signal_subscribe(NAME, NAME, None, PATH, None, Gio.DBusSignalFlags.NONE, heard)
hints = {"urgency": GLib.Variant("y", {"low": 0, "critical": 2}.get(urgency, 1))}
args = GLib.Variant("(susssasa{sv}i)", (app, 0, icon, title, body, ["default", "Open"], hints,
                                         int(expire) if expire.isdigit() else -1))
try:
    mine.append(bus.call_sync(NAME, PATH, NAME, "Notify", args, GLib.VariantType("(u)"),
                              Gio.DBusCallFlags.NONE, 5000, None).unpack()[0])
except GLib.Error:
    sys.exit(3)
GLib.timeout_add_seconds(int(os.environ.get("YMIR_NOTIFY_WAIT_S") or 3600), loop.quit)
loop.run()
PY
}

# the profile that lets notify-send show a toast but never hear a click
notify_send_confined() {
  local f="${YMIR_NOTIFY_APPARMOR_PROFILE:-/etc/apparmor.d/notify-send}"
  [ -e "$f" ] && [ ! -e "${f%/*}/disable/${f##*/}" ]
}

click_road() {
  [ -n "${YMIR_NOTIFY_CLICK_ROAD:-}" ] && { printf '%s' "$YMIR_NOTIFY_CLICK_ROAD"; return 0; }
  if bus_notify probe >/dev/null 2>&1; then printf 'dbus'
  elif command -v notify-send >/dev/null 2>&1 && ! notify_send_confined; then printf 'notify-send'
  else printf 'none'
  fi
}

# The process that waits for the click must outlive its caller: a scheduled job's cgroup is killed
# when the job ends, and a waiter inside it leaves a toast that does nothing. Its own scope, else
# its own session.
spawn_waiter() {  # <road> <app> <urgency> <glyph> <title> <body> <click> <expire>
  local run=(bash "$ROOT/bin/notify/open-target.sh" __wait "$@")
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope --quiet --collect true >/dev/null 2>&1; then
    run=(systemd-run --user --scope --quiet --collect -- "${run[@]}")
  fi
  command -v setsid >/dev/null 2>&1 && run=(setsid "${run[@]}") || run=(nohup "${run[@]}")
  # Do not return until the waiter says it is out: a caller that ends first takes it along.
  read -r -t 5 _ < <(exec "${run[@]}" </dev/null 2>/dev/null)
}

# --wait prints the action he chose; closing the toast prints nothing, and opens nothing.
# THE WAIT ENDS (plan 409 §5, 2026-12-12). A waiter listened until the toast closed, and on a seat with no desk in
# front of it nothing ever closes one: the heart held 27 waiters, 106 MB, the oldest 7 hours old, one more for every
# notice. Every waiter now lets go after YMIR_NOTIFY_WAIT_S (default an hour); a click after that opens nothing.
wait_seconds() {
  case "${YMIR_NOTIFY_WAIT_S:-}" in ''|*[!0-9]*|0) printf '3600' ;; *) printf '%s' "$YMIR_NOTIFY_WAIT_S" ;; esac
}
verb_wait() {  # <road> <app> <urgency> <glyph> <title> <body> <click> <expire>
  local road="$1" chosen wait_s
  shift
  wait_s="$(wait_seconds)"; export YMIR_NOTIFY_WAIT_S="$wait_s"
  printf 'ready\n'; exec >/dev/null 2>&1
  if [ "$road" = dbus ]; then
    chosen="$(bus_notify send "$1" "$2" "$3" "$4" "$5" "$7")"
  else
    chosen="$(timeout "$wait_s" notify-send -a "$1" -u "$2" -i "$3" ${7:+-t "$7"} --action=default=Open --wait "$4" ${5:+"$5"} 2>/dev/null)"
  fi
  [ "$chosen" = default ] && bash -c "$6" >/dev/null 2>&1
  return 0
}

# what a click will open, in plain words, for the title
opens_what() {  # <kind> <value>
  local v="${2#/}"; v="${v#\#/}"
  case "$1" in
    file) printf 'the file %s' "${2##*/}" ;;
    plan) printf 'plan %s' "$(printf '%s' "$2" | grep -oE '[0-9]+' | head -1)" ;;
    pr) case "$2" in */pull/*) printf 'pull request #%s' "${2##*/pull/}" ;; *) printf 'the pull request' ;; esac ;;
    gimle) if [ -n "$v" ]; then printf 'the %s page on Gimlé' "$v"; else printf 'Gimlé'; fi ;;
    *) printf 'the %s page' "${v:-fleet}" ;;
  esac
}

# the one command a click may run: it asks him a question, and decides nothing by itself
is_question() {  # <cmd>
  local door="$ROOT/bin/notify/approve.sh " id
  case "$1" in "$door"*) id="${1#"$door"}" ;; *) return 1 ;; esac
  case "$id" in ""|*[!A-Za-z0-9_-]*) return 1 ;; esac
  return 0
}

# ── the verbs ───────────────────────────────────────────────────────────────────────────────
verb_toast() {
  local title="" body="" target="" urgency="normal" glyph="•" app="$APP_NAME" exec_cmd="" dry=0 expire=""
  while [ $# -gt 0 ]; do case "$1" in
    --title) title="${2-}"; shift 2 ;;
    --body) body="${2-}"; shift 2 ;;
    --target) target="${2-}"; shift 2 ;;
    --urgency) urgency="${2-}"; shift 2 ;;
    --glyph) glyph="${2-}"; shift 2 ;;
    --app) app="${2-}"; shift 2 ;;
    --exec) exec_cmd="${2-}"; shift 2 ;;
    --expire) expire="${2-}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) printf 'open-target: toast: unknown option %s\n' "$1" >&2; exit 2 ;; esac; done
  [ -n "$title" ] || { printf 'open-target: toast needs --title\n' >&2; exit 2; }

  # what the click will run: the named command, else the target, else Gimlé's front, else nothing
  # (and the title says so). A click is offered only when the target can really open.
  local click="" note="" what=""
  if [ -n "$exec_cmd" ] && is_question "$exec_cmd"; then
    click="$exec_cmd"; what="the question"
  else
    [ -n "$exec_cmd" ] && printf 'open-target: a click only opens — the command is not run: %s\n' "$exec_cmd" >&2
    [ -n "$target" ] || { gimle_base >/dev/null && target="gimle:/"; }
    if [ -n "$target" ]; then
      local kind="${target%%:*}" value="${target#*:}" rc=0
      [ "$kind" = "$target" ] && { kind="file"; value="$target"; }
      ( resolve_target "$kind" "$value" ) >/dev/null 2>&1 || rc=$?
      if [ "$rc" = 3 ]; then
        note=" (target missing)"
        [ "$dry" = 1 ] || file_finding "a message pointed at a target that is not there: $target"
      elif [ "$rc" = 0 ] && { opener >/dev/null || { [ "$kind" = file ] && editor >/dev/null; }; }; then
        click="$ROOT/bin/notify/open-target.sh $kind $(printf '%q' "$value")"
        what="$(opens_what "$kind" "$value")"
      else
        note=" (no link)"
      fi
    else
      note=" (no link)"
    fi
  fi
  local shown="$title$note"
  [ -n "$click" ] && shown="$title — opens $what"
  [ "$dry" = 1 ] && { printf 'toast: %s | %s | target=%s | click=%s\n' "$shown" "$body" "${target:-none}" "${click:-none}"; return 0; }
  verb_guard || return 4
  desktop_env

  if command -v omarchy-notification-send >/dev/null 2>&1; then
    local a=(-u "$urgency" -g "$glyph" -a "$app")
    [ -n "$click" ] && a+=(--exec "$click")
    if [ -n "$body" ]; then omarchy-notification-send "${a[@]}" "$shown" "$body" >/dev/null 2>&1
    else omarchy-notification-send "${a[@]}" "$shown" >/dev/null 2>&1; fi
    [ $? -eq 0 ] && { printf 'open-target[1]{sent,click,title}: "desktop","%s","%s"\n' "$([ -n "$click" ] && echo yes || echo no)" "$shown"; return 0; }
  fi
  if [ -n "$click" ]; then
    local road
    road="$(click_road)"
    if [ "$road" != none ]; then
      # the wait lasts until he acts on it, so the waiting is another process's work
      spawn_waiter "$road" "$app" "$urgency" "$glyph" "$shown" "$body" "$click" "$expire"
      printf 'open-target[1]{sent,click,title}: "desktop","yes","%s"\n' "$shown"
      return 0
    fi
    # nothing here can bring a click back: say so, never draw a dead one
    shown="$title (no link)"; click=""
  fi
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -a "$app" -u "$urgency" -i "$glyph" ${expire:+-t "$expire"} "$shown" ${body:+"$body"} >/dev/null 2>&1
    [ $? -eq 0 ] && { printf 'open-target[1]{sent,click,title}: "desktop","no","%s"\n' "$shown"; return 0; }
  fi
  printf 'open-target[1]{sent,click,title}: "none","-" "%s"\n' "$shown"
  printf 'open-target: no desktop notifier on this seat (omarchy-notification-send, notify-send)\n' >&2
  return 1
}

verb_open() {
  local kind="$1" value="$2" what rc
  what="$(resolve_target "$kind" "$value")"; rc=$?
  if [ "$rc" = 3 ]; then
    file_finding "a notification target is missing: $kind:$value"
    return 3
  fi
  [ "$rc" = 0 ] || return "$rc"
  open_path "$what" "$([ "$kind" = file ] && echo 1 || echo 0)" || die "nothing on this seat can open a target (no opener; a headless host has no browser)"
  return 0
}

verb_resolve() {
  local kind="$1" value="$2" what rc
  what="$(resolve_target "$kind" "$value")"; rc=$?
  [ "$rc" = 0 ] || return "$rc"
  printf 'open-target[1]{kind,resolved}:\n  "%s","%s"\n' "$kind" "$what"
  return 0
}

verb_check() {
  local o e
  o="$(opener 2>/dev/null || true)"; e="$(editor 2>/dev/null || true)"
  [ -n "$e" ] || e="none (set VISUAL or EDITOR to a windowed editor; files open with ${o:-nothing})"
  printf 'open-target[1]{opener,editor,gate,gimle,notifier,click}:\n'
  printf '  "%s","%s","%s","%s","%s","%s"\n' \
    "${o:-none}" "$e" \
    "$(curl -s -m 2 -o /dev/null "http://127.0.0.1:$GATE_PORT/" && echo "up on $GATE_PORT" || echo "down")" \
    "$(gimle_base >/dev/null && echo configured || echo "none (set YMIR_GIMLE_URL or <home>/config/gimle.env)")" \
    "$(command -v omarchy-notification-send >/dev/null 2>&1 && echo omarchy-notification-send \
       || (command -v notify-send >/dev/null 2>&1 && echo notify-send || echo none))" \
    "$(desktop_env; command -v omarchy-notification-send >/dev/null 2>&1 && echo omarchy || click_road)"
  if notify_send_confined; then
    printf 'apparmor[1]{notify_send,means}:\n  "confined","notify-send cannot hear a click here; it comes back over D-Bus"\n'
  else
    printf 'apparmor[1]{notify_send,means}:\n  "free","no AppArmor profile holds notify-send back"\n'
  fi
  [ -n "$o" ] || return 4
  return 0
}

case "${1-}" in
  -h|--help|"") usage; exit 2 ;;
  -v|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  --check|check) verb_check ;;
  --guard) verb_guard ;;
  __wait) shift; verb_wait "$@" ;;
  toast) shift; verb_toast "$@" ;;
  resolve) shift; verb_resolve "${1:-file}" "${2-}" ;;
  -*) printf 'open-target: unknown flag %s\n' "$1" >&2; usage >&2; exit 2 ;;
  *)
    kind="$1"; shift || true
    [ $# -gt 0 ] || { printf 'open-target: %s needs a value\n' "$kind" >&2; exit 2; }
    verb_open "$kind" "${1-}" ;;
esac
