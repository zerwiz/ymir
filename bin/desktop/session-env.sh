#!/usr/bin/env bash
# session-env.sh — resolve the graphical session environment of the seat, for callers that arrive
# over ssh (plan 455). Source-safe: defines functions only; executed, it prints the session env.
#
#   session-env.sh show          one TOON row: type, uid, runtime, wayland, display, dbus, xauth, hypr
#   session-env.sh env           `export KEY='value'` lines for the shell that reads them
#   session-env.sh get <VAR>     one value: XDG_RUNTIME_DIR | WAYLAND_DISPLAY | DISPLAY |
#                                DBUS_SESSION_BUS_ADDRESS | XAUTHORITY | XDG_SESSION_TYPE |
#                                HYPRLAND_INSTANCE_SIGNATURE
#
# The session is the seat's own (uid from `id -u`), never another user's: XDG_RUNTIME_DIR defaults
# to /run/user/<uid>; WAYLAND_DISPLAY is the first wayland-<n> socket there; DBUS_SESSION_BUS_ADDRESS
# is unix:path=<runtime>/bus when that socket exists; XAUTHORITY is the mutter XWayland cookie when
# it exists; DISPLAY and HYPRLAND_INSTANCE_SIGNATURE come from `systemctl --user show-environment`
# (else the inherited env, else the Hyprland socket under <runtime>/hypr/*/.socket.sock).
# A seat with neither a Wayland socket nor a display is "none" and the resolver returns 1.
#
# Exit (executed): 0 resolved · 1 no graphical session · 2 usage · 3 refused (show/env/get, no session)

set -u

session_env_uid() { id -u; }

session_env_resolve() {  # sets SESSION_* and exports the vars when a session exists
  local uid rt wl disp dbus xauth typ f hypr senv
  uid="$(id -u)"
  rt="${XDG_RUNTIME_DIR:-/run/user/$uid}"
  [ -d "$rt" ] || rt="/run/user/$uid"
  wl="${WAYLAND_DISPLAY:-}"
  if [ -z "$wl" ] && [ -d "$rt" ]; then
    for f in "$rt"/wayland-*; do
      [ -S "$f" ] || continue
      case "$f" in *.lock) continue ;; esac
      wl="$(basename "$f")"; break
    done
  fi
  dbus="${DBUS_SESSION_BUS_ADDRESS:-}"
  if [ -z "$dbus" ] && [ -S "$rt/bus" ]; then dbus="unix:path=$rt/bus"; fi
  xauth="${XAUTHORITY:-}"
  if [ -z "$xauth" ] && [ -d "$rt" ]; then
    for f in "$rt"/.mutter-Xwaylandauth.*; do
      [ -f "$f" ] && { xauth="$f"; break; }
    done
  fi
  disp="${DISPLAY:-}"
  hypr="${HYPRLAND_INSTANCE_SIGNATURE:-}"
  if [ -z "$disp" ] || [ -z "$hypr" ]; then
    if [ -n "$dbus" ] && command -v systemctl >/dev/null 2>&1; then
      senv="$(DBUS_SESSION_BUS_ADDRESS="$dbus" XDG_RUNTIME_DIR="$rt" \
              systemctl --user show-environment 2>/dev/null || true)"
      if [ -z "$disp" ]; then
        disp="$(printf '%s\n' "$senv" | sed -n 's/^DISPLAY=//p' | head -1)"
      fi
      if [ -z "$hypr" ]; then
        hypr="$(printf '%s\n' "$senv" | sed -n 's/^HYPRLAND_INSTANCE_SIGNATURE=//p' | head -1)"
      fi
    fi
  fi
  if [ -z "$hypr" ] && [ -d "$rt/hypr" ]; then
    for f in "$rt"/hypr/*/.socket.sock "$rt"/hypr/*/Hyprland.sock; do
      [ -S "$f" ] || continue
      hypr="$(basename "$(dirname "$f")")"; break
    done
  fi
  typ="${XDG_SESSION_TYPE:-}"
  if [ -z "$typ" ]; then
    if [ -n "$wl" ]; then typ="wayland"
    elif [ -n "$disp" ]; then typ="x11"
    else typ="none"; fi
  fi
  SESSION_UID="$uid"; SESSION_RUNTIME="$rt"; SESSION_WAYLAND="$wl"; SESSION_DISPLAY="$disp"
  SESSION_DBUS="$dbus"; SESSION_XAUTH="$xauth"; SESSION_TYPE="$typ"; SESSION_HYPR="$hypr"
  export XDG_RUNTIME_DIR="$rt"
  [ -n "$wl" ] && export WAYLAND_DISPLAY="$wl"
  [ -n "$disp" ] && export DISPLAY="$disp"
  [ -n "$dbus" ] && export DBUS_SESSION_BUS_ADDRESS="$dbus"
  [ -n "$xauth" ] && export XAUTHORITY="$xauth"
  [ -n "$hypr" ] && export HYPRLAND_INSTANCE_SIGNATURE="$hypr"
  export XDG_SESSION_TYPE="$typ"
  [ "$typ" != "none" ] && { [ -n "$wl" ] || [ -n "$disp" ]; }
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  print_help() { awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }
  Q() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
  SAY() { printf 'session-env: %s\n' "$*" >&2; }
  VERB="${1:-show}"; shift || true
  case "$VERB" in
    -h|--help|help|"") print_help; exit 0 ;;
    show)
      session_env_resolve || { SAY "no graphical session on this seat (no Wayland socket, no display)"; exit 3; }
      printf 'session-env[1]{type,uid,runtime,wayland,display,dbus,xauth,hypr}:\n  "%s",%s,"%s","%s","%s","%s","%s","%s"\n' \
        "$SESSION_TYPE" "$SESSION_UID" "$(Q "$SESSION_RUNTIME")" "$(Q "$SESSION_WAYLAND")" \
        "$(Q "$SESSION_DISPLAY")" "$(Q "$SESSION_DBUS")" "$(Q "$SESSION_XAUTH")" "$(Q "$SESSION_HYPR")" ;;
    env)
      session_env_resolve || { SAY "no graphical session on this seat (no Wayland socket, no display)"; exit 3; }
      for k in XDG_RUNTIME_DIR WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS XAUTHORITY \
               XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE; do
        v="${!k-}"; [ -n "$v" ] || continue
        printf "export %s='%s'\n" "$k" "$(printf '%s' "$v" | sed "s/'/'\\\\''/g")"
      done ;;
    get)
      k="${1:-}"; [ -n "$k" ] || { SAY "get needs a variable name"; exit 2; }
      case "$k" in
        XDG_RUNTIME_DIR|WAYLAND_DISPLAY|DISPLAY|DBUS_SESSION_BUS_ADDRESS|XAUTHORITY|XDG_SESSION_TYPE|HYPRLAND_INSTANCE_SIGNATURE) ;;
        *) SAY "get takes XDG_RUNTIME_DIR, WAYLAND_DISPLAY, DISPLAY, DBUS_SESSION_BUS_ADDRESS, XAUTHORITY, XDG_SESSION_TYPE or HYPRLAND_INSTANCE_SIGNATURE"; exit 2 ;;
      esac
      session_env_resolve || exit 3
      printf '%s\n' "${!k-}" ;;
    *) SAY "unknown verb '$VERB'"; SAY "help: bin/desktop/session-env.sh --help"; exit 2 ;;
  esac
fi
