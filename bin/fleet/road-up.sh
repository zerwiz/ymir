#!/usr/bin/env bash
# road-up.sh — the hand's road to the fleet: raise it, check it, lower it. One clean line per fact.
#
# A phone has no root, so tailscaled runs as the user with --tun=userspace-networking, and its state lives under
# one stable path so a restart keeps the node. The seats it must reach are read from the fleet registry
# (RULES/07). "The daemon is running" is not the proof: each seat is asked over ssh for its own hostname.
#
#   road-up.sh --role hand [up]       raise the daemon, hand over the sign-in once, check every seat
#   road-up.sh --role hand check      change nothing: report the daemon, the sign-in and every seat
#   road-up.sh --role hand down       stop the daemon this door started
#   road-up.sh --role hand --signin   show the sign-in again
#   road-up.sh --role hand --at-login add this door to the login profile (a marked block, replaced on re-run)
#
# Exit: 0 the road reaches every declared seat · 1 something is missing, and the line says what · 2 usage.
# Overrides: YMIR_TAILSCALE_DIR · YMIR_TAILSCALE · YMIR_TAILSCALED · YMIR_ROAD_SSH · YMIR_HOST
#            YMIR_FLEET_REGISTRY · YMIR_LOGIN_PROFILE
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=road-lib.sh
. "$ROOT/bin/fleet/road-lib.sh"

usage() { printf 'error: %s\nhelp: road-up.sh --role hand [up|check|down] [--signin] [--at-login]\n' "$1" >&2; exit 2; }
ROLE=""; ACTION=up; SHOW_SIGNIN=0; AT_LOGIN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE="${2-}"; shift; [ $# -gt 0 ] && shift ;;
    up|check|down) ACTION="$1"; shift ;;
    --signin) SHOW_SIGNIN=1; shift ;;
    --at-login) AT_LOGIN=1; shift ;;
    -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) usage "unknown argument: $1" ;;
  esac
done
[ -n "$ROLE" ] || usage "--role is required"
[ "$ROLE" = hand ] || usage "this door raises a userspace road for the hand role only; a '$ROLE' seat runs its system tailscaled"

DIR="$(road_state_dir)"; SOCK="$(road_socket)"; PIDFILE="$DIR/tailscaled.pid"; ASKED="$DIR/signin-handed"
TS="$(road_tailscale)"; TSD="${YMIR_TAILSCALED:-tailscaled}"; ME="$(road_self)"

our_daemon() {  # the pid this door started, only while it is still that daemon
  local pid; pid="$(cat "$PIDFILE" 2>/dev/null)" || return 1
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
  if [ -r "/proc/$pid/cmdline" ]; then
    tr '\0' ' ' < "/proc/$pid/cmdline" | grep -qF -- "--socket=$SOCK" || return 1
  fi
  printf '%s' "$pid"
}

if [ "$ACTION" = down ]; then
  if pid="$(our_daemon)"; then
    kill "$pid" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    kill -0 "$pid" 2>/dev/null && { printf 'daemon: STILL UP (pid %s) — it did not stop\n' "$pid"; exit 1; }
    rm -f "$PIDFILE" "$SOCK"
    printf 'daemon: lowered (pid %s) · state kept in %s\n' "$pid" "$DIR"
  else
    printf 'daemon: none started by this door · nothing lowered\n'
  fi
  exit 0
fi

for bin in "$TS" "$TSD"; do
  command -v "$bin" >/dev/null 2>&1 || { printf 'tool: MISSING %s — install the tailscale package for this system, then run this again\n' "$bin"; exit 1; }
done

if [ "$AT_LOGIN" = 1 ]; then
  profile="${YMIR_LOGIN_PROFILE:-$HOME/.profile}"
  begin='# >>> ymir hand road BEGIN (bin/fleet/road-up.sh) >>>'; end='# <<< ymir hand road END <<<'
  tmp="$(mktemp)"
  [ -f "$profile" ] && awk -v b="$begin" -v e="$end" '$0==b{s=1;next} $0==e{s=0;next} !s' "$profile" > "$tmp"
  {
    printf '%s\n' "$begin"
    printf '[ -x "$HOME/ymir-runtime/bin/fleet/road-up.sh" ] && ("$HOME/ymir-runtime/bin/fleet/road-up.sh" --role hand up >/dev/null 2>&1 &)\n'
    printf '%s\n' "$end"
  } >> "$tmp"
  cat "$tmp" > "$profile"; rm -f "$tmp"
  printf 'login: this door runs at login (%s)\n' "$profile"
fi

if [ "$ACTION" = up ] && [ -z "$(road_backend_state)" ]; then
  if ! pid="$(our_daemon)"; then
    mkdir -p "$DIR" && chmod 700 "$DIR" || { printf 'state: cannot create %s\n' "$DIR"; exit 1; }
    rm -f "$SOCK"
    nohup "$TSD" --tun=userspace-networking --statedir="$DIR" --socket="$SOCK" >>"$DIR/tailscaled.log" 2>&1 </dev/null &
    echo "$!" > "$PIDFILE"
  fi
  for _ in $(seq 1 "${YMIR_ROAD_WAIT_TICKS:-40}"); do [ -n "$(road_backend_state)" ] && break; sleep 0.25; done
fi

state="$(road_backend_state)"
if [ -z "$state" ]; then
  printf 'daemon: DOWN — no answer on %s (log: %s/tailscaled.log)\n' "$SOCK" "$DIR"
  printf 'raise: bin/fleet/road-up.sh --role hand up\n'
  exit 1
fi
printf 'daemon: up (userspace)\n'
printf 'state: %s\n' "$DIR"
# a phone often calls itself "localhost"; every other fact here is looked up by the registry name
if reg="$(road_registry)" && [ -r "$reg" ] && ! python3 -c 'import json,sys
h=(json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
sys.exit(0 if "hand" in (h.get("roles") or []) else 1)' "$reg" "$ME" 2>/dev/null; then
  printf 'name: this machine answers to "%s", which the registry gives no hand role — set YMIR_HOST to its registry name\n' "$ME"
fi

# signed in but switched off: switching on needs no operator
if [ "$ACTION" = up ] && [ "$state" = Stopped ]; then
  timeout 20 "$TS" --socket="$SOCK" up --timeout=10s >/dev/null 2>&1
  state="$(road_backend_state)"
fi

if [ "$state" != Running ]; then
  cmd="$TS --socket=$SOCK up --hostname=$ME"
  if [ "$ACTION" = up ] && { [ ! -e "$ASKED" ] || [ "$SHOW_SIGNIN" = 1 ]; }; then
    out="$(timeout 20 "$TS" --socket="$SOCK" up --hostname="$ME" --timeout=10s 2>&1)"
    url="$(printf '%s\n' "$out" | grep -oE 'https://[^[:space:]]+' | head -1)"
    date -u +%Y-%m-%dT%H:%M:%SZ > "$ASKED"
    if [ -n "$url" ]; then printf 'sign-in: OWED — open this once, as the operator: %s\n' "$url"
    else printf 'sign-in: OWED — run once, as the operator: %s\n' "$cmd"; fi
  elif [ -e "$ASKED" ]; then
    printf 'sign-in: OWED — handed over %s; show it again: bin/fleet/road-up.sh --role hand --signin\n' "$(cat "$ASKED")"
  else
    printf 'sign-in: OWED — raise the road to get the link: bin/fleet/road-up.sh --role hand up\n'
  fi
  printf 'seats: not measured — the node is not signed in (%s)\n' "$state"
  exit 1
fi
rm -f "$ASKED"
printf 'sign-in: done\n'

seats="$(road_seats heart,dev,forge,hand,rented-dev)" || { printf 'seats: no readable fleet registry\n'; exit 1; }
opts=(); road_ssh_opts opts
missing=0; counted=0
while IFS=$'\x1f' read -r name user tail; do
  [ -n "$name" ] || continue
  # a row with no tailnet name is a placeholder, not a declared road
  [ -n "$tail" ] || { printf 'seat %s: none — no tailnet name in the registry\n' "$name"; continue; }
  counted=$((counted + 1))
  if [ -z "$user" ]; then
    printf 'seat %s: none — no ssh user in the registry\n' "$name"; missing=$((missing + 1)); continue
  fi
  if timeout 12 "$(road_ssh_bin)" "${opts[@]}" "$user@$tail" hostname </dev/null >/dev/null 2>&1; then
    printf 'seat %s: up (tailnet-userspace) · measured %s\n' "$name" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  else
    printf 'seat %s: none — no answer over ssh\n' "$name"; missing=$((missing + 1))
  fi
done <<< "$seats"
[ "$counted" -gt 0 ] || { printf 'seats: the registry declares no other seat with a tailnet name\n'; exit 1; }
printf 'road: %s of %s declared seats reached\n' "$((counted - missing))" "$counted"
[ "$missing" -eq 0 ]
