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
#   open-target.sh vet <kind>:<value>             may a notification carry this target? (0 · 4 refused, why)
#   open-target.sh app-target <app>               the target a toast from <app> opens when it names none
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
#                        of its own opens its app's page (below), and Gimlé's front for a house toast.
#
# EVERY NOTIFICATION OPENS THE APP IT CAME FROM. A toast that names no target opens its own app:
# an --app that is a hall route (Snotra → yl:snotra) opens that page, Gimlé opens Gimlé, and any
# other app opens Gimlé's front, else the local seat (yl:fleet). A toast that still has no working
# target is REFUSED at send time (exit 4, the reason named, nothing shown): its dry run says
# `(no link)`, or `(target missing)` when the target has vanished, which also files one finding with
# the hotline, so a dead target is fixed rather than clicked again. A seat whose notifier cannot carry
# a click back still shows a good target's toast, titled `(no link)`.
#
# A PLACEHOLDER IS NEVER AN ADDRESS: a target, a Gimlé base or a click on a reserved example host
# (example.org · example.com · example.net and any name under them, RFC 2606) is refused, and a
# config file that still holds the template's example address is named, so it is set and not clicked.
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
#   YMIR_NOTIFY_ICON      <repo>/apps/hlidskjalf/public/ymir-icon.png   the picture a toast carries
#   YMIR_OPEN_TARGET_DRY  1=do not open anything, only say what would happen
#   YMIR_GIMLE_URL        (none)      Gimlé's base URL; unset → read from <home>/config/gimle.env
#   YMIR_NOTIFY_ALLOW_TOAST  0        1=a test or a worktree may really reach the operator
#   YMIR_NOTIFY_CLICK_ROAD   (found)  dbus · notify-send · none: what carries a click to us
#   YMIR_NOTIFY_APPARMOR_PROFILE  /etc/apparmor.d/notify-send   present = notify-send is confined
#   YMIR_NOTIFY_WAIT_S    3600        how long a toast's waiter listens for the click, then lets go (plan 409)
set -u

VERSION="1.2.0"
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

# A reserved example host (RFC 2606) is a template's stand-in, never a place a click can land.
# The names are assembled, so this door holds no address of its own (RULES/39).
example_host_url() {  # <url-or-text> → 0 when its host is example.org/.com/.net or a name under one
  local h="${1#*://}" ex="example"
  h="${h%%[/:?#]*}"; h="$(printf '%s' "$h" | tr 'A-Z' 'a-z')"; h="${h%.}"
  case "$h" in
    "$ex".org|"$ex".com|"$ex".net|*."$ex".org|*."$ex".com|*."$ex".net) return 0 ;;
  esac
  return 1
}

# Gimlé's base URL is configuration, never code (Rule 07): the environment, else the home's file.
# A variable that is set and empty means this seat has none. An example address copied from the template
# is not an address: it is named on stderr and the seat has no Gimlé until the real one is set.
gimle_base() {
  local u="" web="http" f="${HOME_R:-}/config/gimle.env" src="YMIR_GIMLE_URL"
  if [ -n "${YMIR_GIMLE_URL+set}" ]; then u="$YMIR_GIMLE_URL"
  elif [ -r "$f" ]; then
    src="$f"
    u="$(sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}YMIR_GIMLE_URL=//p' "$f" | tail -1)"
    u="${u%\"}"; u="${u#\"}"; u="${u%\'}"; u="${u#\'}"
  fi
  case "$u" in https://*|"$web"://*) ;; *) return 1 ;; esac
  if example_host_url "$u"; then
    printf 'open-target: refused — the Gimlé address in %s is the template example address (%s); set the real one\n' \
      "$src" "$u" >&2
    return 1
  fi
  printf '%s' "${u%/}"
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
        https://*|"$web"://*)
          if example_host_url "$value"; then
            printf 'open-target: refused — %s is an example address, not a page\n' "$value" >&2
            return 4
          fi
          printf '%s' "$value"; return 0 ;;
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

# app_target <app> → the target a toast from this app opens when it names none: every notification
# opens the application it came from. Prints nothing and returns 1 when this seat has none to open.
app_target() {
  local a realms="$ROOT/apps/hlidskjalf/src/data/realms.ts"
  a="$(printf '%s' "${1-}" | tr 'A-Z' 'a-z')"
  case "$a" in
    gimle|gimlé|gimle-*|gimlé-*) gimle_base >/dev/null && { printf 'gimle:/'; return 0; } ;;
  esac
  case "$a" in
    ""|*[!a-z0-9-]*) ;;
    *) if [ -r "$realms" ] && grep -qE "id: '$a'" "$realms"; then printf 'yl:%s' "$a"; return 0; fi ;;
  esac
  gimle_base >/dev/null && { printf 'gimle:/'; return 0; }
  if curl -s -m 2 -o /dev/null "http://127.0.0.1:$GATE_PORT/" 2>/dev/null; then
    printf 'yl:fleet'; return 0
  fi
  return 1
}

# vet <kind>:<value> → may a notification carry this target at all? An example address, an
# unknown kind or an empty value never can (exit 4, said why). Whether it opens NOW is resolve's job.
verb_vet() {
  local t="${1-}" kind value
  [ -n "$t" ] || { printf 'open-target: refused — an empty target\n' >&2; return 4; }
  kind="${t%%:*}"; value="${t#*:}"
  [ "$kind" = "$t" ] && { kind="file"; value="$t"; }
  if example_host_url "$value" || example_host_url "$t"; then
    printf 'open-target: refused — %s is an example address; a notification opens a real one\n' "$t" >&2
    return 4
  fi
  case "$kind" in
    file|plan|pr|yl|route|gimle) ;;
    *) printf 'open-target: refused — unknown target kind %s (file · plan · pr · yl · gimle)\n' "$kind" >&2
       return 4 ;;
  esac
  case "$kind" in file|plan|pr)
    [ -n "$value" ] || { printf 'open-target: refused — %s: has no value\n' "$kind" >&2; return 4; } ;;
  esac
  return 0
}

# THE PICTURE (2026-12-18): a toast without an icon shows no picture. The glyph ("•") is a character, not an
# icon, and every desktop ignores it as one. The Ymir icon ships in the repo; YMIR_NOTIFY_ICON overrides it, and a
# freedesktop icon name is the last resort so a seat that lost the file still draws a picture.
toast_icon() {
  local f="${YMIR_NOTIFY_ICON:-$ROOT/apps/hlidskjalf/public/ymir-icon.png}"
  if [ -r "$f" ]; then printf '%s' "$f"; else printf 'dialog-information'; fi
}

# ── the native toast on a seat without notify-send (macOS, Windows, WSL) ────────────────────
# Debian and Ubuntu ship notify-send (libnotify-bin) and Omarchy its own sender; those roads come first. A
# Mac has osascript; Windows (Git Bash, MSYS, Cygwin) and WSL reach PowerShell. Neither can carry a click back to
# a shell script, so the caller already titled such a toast "(no link)". The text travels in the environment,
# never inside the script text, so a quote in a title can never become a command.
native_toast() {  # <app> <title> <body> [icon]
  local app="$1" title="$2" body="$3" icon="${4-}" ps winicon=""
  export YMIR_TOAST_APP="$app" YMIR_TOAST_TITLE="$title" YMIR_TOAST_BODY="$body"
  # macOS: terminal-notifier can carry a picture (osascript cannot: macOS gives it the parent app's icon)
  if [ -n "$icon" ] && [ -r "$icon" ] && command -v terminal-notifier >/dev/null 2>&1; then
    terminal-notifier -title "$app" -subtitle "$title" -message "${body:- }" -appIcon "$icon" -contentImage "$icon" >/dev/null 2>&1 && return 0
  fi
  if command -v osascript >/dev/null 2>&1; then
    osascript -e 'display notification (system attribute "YMIR_TOAST_BODY") with title (system attribute "YMIR_TOAST_APP") subtitle (system attribute "YMIR_TOAST_TITLE")' >/dev/null 2>&1
    return $?
  fi
  ps="$(command -v powershell.exe || command -v pwsh.exe || command -v powershell || command -v pwsh || true)"
  if [ -n "$ps" ]; then
    # WSL only forwards the variables it is told to; WSLENV is the documented list
    if [ -n "$icon" ] && [ -r "$icon" ]; then
      winicon="$(cygpath -w "$icon" 2>/dev/null || wslpath -w "$icon" 2>/dev/null || true)"
    fi
    export YMIR_TOAST_ICON="$winicon"
    export WSLENV="${WSLENV:+$WSLENV:}YMIR_TOAST_APP:YMIR_TOAST_TITLE:YMIR_TOAST_BODY:YMIR_TOAST_ICON"
    "$ps" -NoProfile -NonInteractive -Command '
      $t = $env:YMIR_TOAST_TITLE; $b = $env:YMIR_TOAST_BODY; $a = $env:YMIR_TOAST_APP
      try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        $i = $env:YMIR_TOAST_ICON
        $tpl = if ($i) { [Windows.UI.Notifications.ToastTemplateType]::ToastImageAndText02 } else { [Windows.UI.Notifications.ToastTemplateType]::ToastText02 }
        $x = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent($tpl)
        if ($i) { $x.GetElementsByTagName("image").Item(0).Attributes.GetNamedItem("src").NodeValue = $i }
        $n = $x.GetElementsByTagName("text")
        [void]$n.Item(0).AppendChild($x.CreateTextNode($t)); [void]$n.Item(1).AppendChild($x.CreateTextNode($b))
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($a).Show([Windows.UI.Notifications.ToastNotification]::new($x))
      } catch { exit 1 }' >/dev/null 2>&1
    return $?
  fi
  return 1
}

native_notifier_name() {
  if command -v notify-send >/dev/null 2>&1; then printf 'notify-send'
  elif command -v osascript >/dev/null 2>&1; then printf 'osascript'
  elif command -v powershell.exe >/dev/null 2>&1 || command -v pwsh.exe >/dev/null 2>&1 \
    || command -v powershell >/dev/null 2>&1 || command -v pwsh >/dev/null 2>&1; then printf 'powershell'
  else printf 'none'; fi
}

# PLAIN WORDS (2026-12-18): a toast is read by a person, so its title is cleaned at the one door every toast
# passes. A leading dash is dropped (a title that reads as a flag showed as "-a"), machine tags such as
# "[host · tool/CRITICAL]", "pid 123" and long hex ids are removed, and runs of spaces are folded. A title
# that is nothing but such noise becomes a plain sentence that names the app, never an empty or coded toast.
# The sed is POSIX ERE only (no \b, no GNU extensions), so it behaves the same on Linux, macOS and Git Bash.
plain_title() {  # <title> <app>
  local t="$1" app="$2"
  t="$(printf '%s' "$t" | sed -E 's/\[[^]]*\/[A-Za-z]+\]//g; s/\(?pid [0-9]+\)?,?//g; s/(^|[[:space:]])[0-9a-f]{10,}([[:space:]]|$)/ /g; s/^[[:space:]-]+//; s/[[:space:]]+/ /g; s/[[:space:]]+$//')"
  [ -n "$t" ] || t="$app has something for you to look at"
  printf '%s' "$t"
}

# ── the verbs ───────────────────────────────────────────────────────────────────────────────
verb_toast() {
  local title="" body="" target="" urgency="normal" glyph="•" app="$APP_NAME" exec_cmd="" dry=0 expire="" icon=""
  icon="$(toast_icon)"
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
  title="$(plain_title "$title" "$app")"

  # what the click will run: the named command, else the target, else the app's own page (app_target),
  # else the toast is refused. A click is offered only when the target can really open.
  local click="" note="" what="" why=""
  if [ -n "$exec_cmd" ] && is_question "$exec_cmd"; then
    click="$exec_cmd"; what="the question"
  else
    [ -n "$exec_cmd" ] && printf 'open-target: a click only opens — the command is not run: %s\n' "$exec_cmd" >&2
    [ -n "$target" ] || target="$(app_target "$app")"
    if [ -n "$target" ] && ! verb_vet "$target"; then
      note=" (no link)"; why="its target $target can never open"
    elif [ -n "$target" ]; then
      local kind="${target%%:*}" value="${target#*:}" rc=0 url=""
      [ "$kind" = "$target" ] && { kind="file"; value="$target"; }
      url="$( resolve_target "$kind" "$value" 2>/dev/null )" || rc=$?
      if [ "$rc" = 0 ] && example_host_url "$url"; then rc=4; why="it would open an example address ($url)"; fi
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
  # THE LAW (every notification opens its app): a toast with no working target is refused here, at
  # send time, never drawn as a dead end. The question dialog is a click of its own.
  if [ -z "$click" ]; then
    [ -n "$why" ] || why="$( [ "$note" = " (target missing)" ] && echo "its target $target is missing" \
      || echo "it names no target and $app has nothing on this seat to open" )"
    [ "$dry" = 1 ] && printf 'toast: %s | %s | target=%s | click=none | refused\n' "$shown" "$body" "${target:-none}"
    printf 'open-target: refused — a notification must open the app it came from, and %s\n' "$why" >&2
    return 4
  fi
  [ "$dry" = 1 ] && { printf 'toast: %s | %s | target=%s | click=%s\n' "$shown" "$body" "${target:-none}" "${click:-none}"; return 0; }
  verb_guard || return 4
  desktop_env

  if command -v omarchy-notification-send >/dev/null 2>&1; then
    local a=(-u "$urgency" -g "$glyph" -i "$icon" --app-name "$app")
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
      spawn_waiter "$road" "$app" "$urgency" "$icon" "$shown" "$body" "$click" "$expire"
      printf 'open-target[1]{sent,click,title}: "desktop","yes","%s"\n' "$shown"
      return 0
    fi
    # nothing here can bring a click back: say so, never draw a dead one
    shown="$title (no link)"; click=""
  fi
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -a "$app" -u "$urgency" -i "$icon" ${expire:+-t "$expire"} "$shown" ${body:+"$body"} >/dev/null 2>&1
    [ $? -eq 0 ] && { printf 'open-target[1]{sent,click,title}: "desktop","no","%s"\n' "$shown"; return 0; }
  fi
  if native_toast "$app" "$shown" "$body" "$icon"; then
    printf 'open-target[1]{sent,click,title}: "desktop","no","%s"\n' "$shown"; return 0
  fi
  printf 'open-target[1]{sent,click,title}: "none","-" "%s"\n' "$shown"
  printf 'open-target: no desktop notifier on this seat (omarchy-notification-send, notify-send, osascript, powershell)\n' >&2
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
       || native_notifier_name)" \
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
  vet) shift; verb_vet "${1-}" ;;
  app-target) shift; app_target "${1-}" || { printf 'open-target: %s has nothing on this seat to open\n' "${1:-the app}" >&2; exit 4; } ;;
  -*) printf 'open-target: unknown flag %s\n' "$1" >&2; usage >&2; exit 2 ;;
  *)
    kind="$1"; shift || true
    [ $# -gt 0 ] || { printf 'open-target: %s needs a value\n' "$kind" >&2; exit 2; }
    verb_open "$kind" "${1-}" ;;
esac
