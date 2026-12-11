#!/usr/bin/env bash
# mimir-bridge.sh — raise/lower the well bridge (Mimirsbrunn on :4602).
# The engram engine speaks CLI + MCP; this keeps its HTTP face alive so the gate
# API, `bin/records/mimir.sh`, and the session start can drink from the well.
#
# Usage: bin/bridge/mimir-bridge.sh [--start|--stop|--status] [--port N] [--foreground]
#
# TWO DOORS, ONE WELL (RULES/25, RULES/39). Where the engine can be imported, this
# box SERIES it: the bridge is local. Where it cannot — a `hand` on Android/Termux,
# where engram's native pieces have no build — the same command raises the DOOR
# (bin/records/well-door.sh) to the heart's well, so `--start` is not a command that
# works on one role and fails on another. `--status` names which of the two answered.
#        bin/bridge/mimir-bridge.sh --foreground  # stay in the foreground (a systemd unit
#                                          # supervises this process directly — no self-daemon)
set -u
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _yc in "${ROOT:-}/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/hoard-lib.sh"; do
    [ -n "$_yc" ] && [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yc
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi

# --- portability shim: bin/fleet/ymir-platform.sh --------------------------------
if [ -z "${YMIR_PLATFORM_LOADED:-}" ]; then
  for _ymir_c in "$(git rev-parse --show-toplevel 2>/dev/null)/bin/fleet/ymir-platform.sh"                  "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/bin/fleet/ymir-platform.sh"; do
    [ -n "$_ymir_c" ] && [ -r "$_ymir_c" ] && { . "$_ymir_c"; YMIR_PLATFORM_LOADED=1; break; }
  done
  unset _ymir_c
fi

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"

# The roots that live OUTSIDE the code tree: this machine's records and the
# runtime state belong to the home the operator chose at installation, never in
# the tree — a packaged install replaces its tree on upgrade (Rule 04).
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yr="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yc in "$_yr/hoard-lib.sh" "$_yr/../vault/hoard-lib.sh" "$_yr/../../vault/hoard-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yr _yc
fi
hoard_state_dir YMIR_STATE_DIR
hoard_data_dir YMIR_DATA_DIR
# THE PIN SERVES, NEVER A WORKTREE (RULES/51; 2026-12-11: a bridge raised by a canary ran from a worktree that
# was then deleted, so no restart could bring it back). A seat with a pinned runtime raises the pin's bridge,
# whichever tree this script was called from. YMIR_BRIDGE_FROM_TREE=1 is for testing a change to the bridge.
BRIDGE="$ROOT/bin/bridge/mimir-bridge.py"
_pin="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
if [ "${YMIR_BRIDGE_FROM_TREE:-0}" != 1 ] && [ -r "$_pin/bin/bridge/mimir-bridge.py" ]; then
  BRIDGE="$_pin/bin/bridge/mimir-bridge.py"
fi
unset _pin
# The well is ONE memory and it lives in the hoard — always. An explicit
# ENGRAM_DB is the operator's escape hatch; without it the hoard decides.
if [ -n "${ENGRAM_DB:-}" ]; then
  DB="$ENGRAM_DB"
else
  hoard_memory_store DB
fi
PORT="${MIMIRSBRUNN_PORT:-4602}"
PID_FILE="${YMIR_STATE_DIR:-$YMIR_HOME/state}/mimir-bridge.pid"
LOG_FILE="${YMIR_STATE_DIR:-$YMIR_HOME/state}/mimir-bridge.log"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="start"
FOREGROUND=0
while [ $# -gt 0 ]; do
  case "$1" in
    --start|"") ACTION=start; shift ;;
    --stop) ACTION=stop; shift ;;
    --status) ACTION=status; shift ;;
    --foreground) FOREGROUND=1; shift ;;
    --port) PORT=${2-}; shift 2 ;;
    --python) ACTION=python; shift ;;
    *) printf 'error: unknown flag %s\nhelp: bin/bridge/mimir-bridge.sh [--start|--stop|--status|--foreground|--python]\n' "$1" >&2; exit 2 ;;
  esac
done

listening() { (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && return 0 || return 1; }
bridge_pid_alive() { # 0 when THIS box owns the process on the port (not a borrowed door)
  [ -r "$PID_FILE" ] || return 1
  local pid; pid=$(tr -d '[:space:]' <"$PID_FILE" 2>/dev/null)
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

# The ONE engram-interpreter resolver. engram needs Python >=3.12,<3.14, which the
# system python may not be: prefer a recorded interpreter, then a compatible one
# on PATH, and only then python3. `--python` prints it, so the well's log tool and
# the bridge itself never disagree about which python owns the store.
resolve_python() {
  local py="${YMIR_ENGRAM_PYTHON:-}"
  if [ -z "$py" ] && [ -r "${YMIR_ENGRAM_PY:-$HOME/.config/ymir/engram-python}" ]; then
    py="$(cat "${YMIR_ENGRAM_PY:-$HOME/.config/ymir/engram-python}" 2>/dev/null)"
  fi
  if [ -z "$py" ]; then
    for c in python3.12 python3.13; do
      command -v "$c" >/dev/null 2>&1 && { py="$c"; break; }
      [ -x "$HOME/.local/bin/$c" ] && { py="$HOME/.local/bin/$c"; break; }
    done
  fi
  [ -n "$py" ] || py=python3
  # A unit's PATH is short: a bare name recorded from a shell (python3.12 in ~/.local/bin) is not on it,
  # and the bridge then read "no local engine" and died at every start.
  case "$py" in
    */*) ;;
    *) command -v "$py" >/dev/null 2>&1 || { [ -x "$HOME/.local/bin/$py" ] && py="$HOME/.local/bin/$py"; } ;;
  esac
  printf '%s' "$py"
}

case "$ACTION" in
  python)
    resolve_python; printf '\n'; exit 0 ;;
  status)
    if listening; then
      # Which door answered: a local engine, or the heart's well borrowed over ssh.
      # Naming it honestly is the difference between a green and a lie (2026-10-21).
      if bridge_pid_alive; then state="up (local)"; else state="up (door)"; fi
      printf 'well[1]{port,status}:\n  %s,"%s"\n' "$PORT" "$state"
    else printf 'well[1]{port,status}:\n  %s,"down"\n' "$PORT"; fi
    exit 0 ;;
  stop)
    stopped=0
    # the bridge's own transient unit (plan 405, F9): stopped through systemd, or Restart= revives it
    if command -v systemctl >/dev/null 2>&1 \
       && systemctl --user is-active --quiet "${YMIR_BRIDGE_UNIT:-ymir-mimir-bridge}.service" 2>/dev/null; then
      systemctl --user stop "${YMIR_BRIDGE_UNIT:-ymir-mimir-bridge}.service" 2>/dev/null && stopped=1
    fi
    if [ -r "$PID_FILE" ]; then pid=$(tr -d '[:space:]' <"$PID_FILE"); if kill "$pid" 2>/dev/null; then stopped=1; fi; rm -f "$PID_FILE"; fi
    if listening; then ymir_kill_matching "bin/bridge/mimir-bridge.py" 2>/dev/null && stopped=1; fi
    # A borrowed door is closed by its own owner, or a hand leaves an ssh forward
    # standing for a well it no longer uses.
    if [ "$stopped" = 0 ] && [ -x "$ROOT/bin/records/well-door.sh" ] && listening; then
      "$ROOT/bin/records/well-door.sh" down >/dev/null 2>&1 && stopped=1
    fi
    if [ "$stopped" = 1 ]; then printf 'well: stopped\n'; else printf 'well: already stopped\n'; fi
    exit 0 ;;
esac

if listening; then
  pgrep -f "bin/bridge/mimir-bridge.py" >"$PID_FILE" 2>/dev/null || true
  printf 'well[1]{port,status}:\n  %s,"already up"\n' "$PORT"
  exit 0
fi
[ -e "$BRIDGE" ] || { printf 'error: bridge not found: %s\nhelp: expected bin/bridge/mimir-bridge.py\n' "$BRIDGE" >&2; exit 1; }
PY="$(resolve_python)"
if ! "$PY" -c "import engram" 2>/dev/null; then
  # PROBE, NEVER ASSUME (RULES/25). No local engine under this interpreter means this
  # box is a `hand` or a box that cannot build engram's native pieces — the well is then
  # the heart's, reached through the door. Same command, same answer, every role.
  DOOR="$ROOT/bin/records/well-door.sh"
  if [ -x "$DOOR" ]; then
    printf 'well: no local engine under %s — raising the door to the heart\n' "$PY" >&2
    if "$DOOR" up >/dev/null 2>&1 && listening; then
      printf 'well[1]{port,store,status}:\n  %s,"door","borrowed from the heart"\n' "$PORT"
      exit 0
    fi
    printf 'error: no local engine under %s, and the door to the heart did not answer\nhelp: bin/records/well-door.sh status\n' "$PY" >&2
    exit 1
  fi
  printf 'error: engram not installed for %s\nhelp: bin/engine/prereq-ensure.sh engram   (installs it into a compatible Python)\n' "$PY" >&2; exit 1
fi

mkdir -p "$YMIR_STATE_DIR" "$(dirname "$DB")"
if [ "$FOREGROUND" = 1 ]; then
  # A systemd unit owns this process: no self-daemon, no pid file, no port
  # poll — the bridge is the unit, and the unit's truth is the process's.
  exec env ENGRAM_DB="$DB" MIMIRSBRUNN_PORT="$PORT" "$PY" "$BRIDGE"
fi
# THE BRIDGE OUTLIVES ITS CALLER, AND ITS LOG OUTLIVES A RESTART (plan 405, F9 — measured 2026-12-10).
# A seat whose roles own no `mimir` unit raised the bridge with nohup inside the CALLER's cgroup (a
# desktop shell's service, a session's scope), so it died with that session; the next start then
# truncated this log and erased the only evidence of why. Each start is now stamped and APPENDED,
# and the bridge is raised in this order:
#   1. the seat's own mimir.service, where the roles install one (it runs --foreground);
#   2. else its own transient user unit (systemd-run --user, Restart=on-failure), out of the caller's
#      cgroup, with stdout/stderr appended here and its death recorded in the user journal;
#   3. else (no user systemd: a Mac, Termux, a container, or YMIR_BRIDGE_SYSTEMD_RUN=none) nohup.
BRIDGE_UNIT="${YMIR_BRIDGE_UNIT:-ymir-mimir-bridge}"
SYSTEMD_RUN="${YMIR_BRIDGE_SYSTEMD_RUN:-systemd-run}"
printf '\n==== mimir-bridge start %s (by pid %s, port %s) ====\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$$" "$PORT" >>"$LOG_FILE"
_road="nohup"
if [ "$SYSTEMD_RUN" != none ] && command -v systemctl >/dev/null 2>&1 \
   && systemctl --user cat mimir.service >/dev/null 2>&1; then
  if systemctl --user start mimir.service >/dev/null 2>&1; then
    _road="mimir.service"
    systemctl --user show -p MainPID --value mimir.service 2>/dev/null >"$PID_FILE" || true
  fi
fi
if [ "$_road" = nohup ] && [ "$SYSTEMD_RUN" != none ] && command -v "$SYSTEMD_RUN" >/dev/null 2>&1 \
   && command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  _py_abs="$(command -v "$PY" 2>/dev/null || printf '%s' "$PY")"
  systemctl --user reset-failed "$BRIDGE_UNIT.service" >/dev/null 2>&1 || true
  if "$SYSTEMD_RUN" --user --unit="$BRIDGE_UNIT" --collect --quiet \
       -p Restart=on-failure -p RestartSec=5 \
       -p "StandardOutput=append:$LOG_FILE" -p "StandardError=append:$LOG_FILE" \
       --setenv=ENGRAM_DB="$DB" --setenv=MIMIRSBRUNN_PORT="$PORT" \
       "$_py_abs" "$BRIDGE" >/dev/null 2>>"$LOG_FILE"; then
    _road="$BRIDGE_UNIT.service"
    systemctl --user show -p MainPID --value "$BRIDGE_UNIT.service" 2>/dev/null >"$PID_FILE" || true
  fi
  unset _py_abs
fi
if [ "$_road" = nohup ]; then
  ENGRAM_DB="$DB" MIMIRSBRUNN_PORT="$PORT" nohup "$PY" "$BRIDGE" >>"$LOG_FILE" 2>&1 &
  echo $! >"$PID_FILE"
fi
printf 'mimir-bridge: raised through %s\n' "$_road" >>"$LOG_FILE"
sleep 3
if listening; then
  printf 'well[1]{port,store,status}:\n  %s,"%s","started"\n' "$PORT" "${DB#"$ROOT"/}"
else
  printf 'error: well failed to start; see %s\n' "${LOG_FILE#"$ROOT"/}" >&2
  exit 1
fi
