#!/usr/bin/env bash
# road-lib.sh — one owner for HOW this machine reaches another one (RULES/07: the fleet registry names the
# seats; nothing here names one).
#
# A seat without root (a phone, the `hand` role) runs tailscaled in userspace-networking mode. There is no TUN
# device there, so plain ssh to a tailnet name cannot connect: the connection has to go through
# `tailscale nc`. Every door that opens ssh to another seat asks this file for its options, so the userspace
# road works in all of them or in none.
#
#   road_state_dir              where the userspace daemon keeps its state, socket, log and pid
#   road_userspace_up           0 when this machine's userspace daemon is up and signed in
#   road_kind                   tailnet-userspace | tailnet — the road a remote answer arrived by
#   road_ssh_opts <array-name>  fill the array with the ssh options this machine needs
#   road_self                   this machine's name in the registry (YMIR_HOST, else the short hostname)
#   road_registry               the registry file (YMIR_FLEET_REGISTRY, else the home's)
#   road_intermittent [name]    0 when the registry marks the seat (default: this one) "intermittent": it sleeps
#   road_seats <role,...>       name, user, tailnet (separated by \x1f, so an empty field stays empty) for seats
#                               holding a role, in the order the roles are given; this machine is left out
#
# Overrides: YMIR_TAILSCALE_DIR · YMIR_TAILSCALE · YMIR_TAILSCALED · YMIR_ROAD_SSH

ROAD_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

road_state_dir() { printf '%s' "${YMIR_TAILSCALE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir/tailscale}"; }
road_socket() { printf '%s/tailscaled.sock' "$(road_state_dir)"; }
road_tailscale() { printf '%s' "${YMIR_TAILSCALE:-tailscale}"; }

road_backend_state() {  # the userspace daemon's own word: Running, NeedsLogin, ... or nothing
  [ -e "$(road_socket)" ] || return 1
  timeout 5 "$(road_tailscale)" --socket="$(road_socket)" status --json 2>/dev/null \
    | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("BackendState",""))
except Exception: sys.exit(1)'
}

road_userspace_up() { [ "$(road_backend_state)" = Running ]; }

road_kind() { if road_userspace_up; then printf 'tailnet-userspace'; else printf 'tailnet'; fi; }

road_ssh_bin() { printf '%s' "${YMIR_ROAD_SSH:-ssh}"; }

road_proxy_command() {  # the ProxyCommand a userspace seat needs, or nothing
  road_userspace_up || return 0
  local bin; bin="$(command -v "$(road_tailscale)")" || return 0
  printf "'%s' --socket='%s' nc %%h %%p" "$bin" "$(road_socket)"
}

road_ssh_opts() {  # <array-name>
  local -n _opts="$1"
  _opts=(-o BatchMode=yes -o ConnectTimeout="${YMIR_ROAD_CONNECT_TIMEOUT:-5}" -o StrictHostKeyChecking=accept-new)
  local proxy; proxy="$(road_proxy_command)"
  if [ -n "$proxy" ]; then _opts+=(-o "ProxyCommand=$proxy"); fi
}

road_self() { printf '%s' "${YMIR_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}"; }

road_registry() {
  if [ -n "${YMIR_FLEET_REGISTRY:-}" ]; then printf '%s' "$YMIR_FLEET_REGISTRY"; return 0; fi
  local home=""
  if ! command -v ymir_home_root >/dev/null 2>&1; then
    # shellcheck source=../vault/hoard-lib.sh
    . "$ROAD_LIB_DIR/../vault/hoard-lib.sh" 2>/dev/null || true
  fi
  ymir_home_root home 2>/dev/null || home="${YMIR_HOME:-}"
  [ -n "$home" ] || return 1
  printf '%s/hodd/data/fleet.json' "$home"
}

road_intermittent() {  # [name]
  local reg; reg="$(road_registry)" || return 1
  python3 "$ROAD_LIB_DIR/roads_record.py" intermittent "$reg" "${1:-$(road_self)}"
}

road_seats() {  # <role,...>
  local reg; reg="$(road_registry)" || return 1
  [ -r "$reg" ] || return 1
  python3 - "$reg" "$1" "$(road_self)" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); roles = sys.argv[2].split(","); me = sys.argv[3]
hosts = d.get("hosts") or {}
seen = set()
for role in roles:
    names = [n for n, h in hosts.items() if role in (h.get("roles") or [])]
    if role == "heart" and d.get("heart") in hosts:
        names = [d["heart"]] + [n for n in names if n != d["heart"]]
    for name in names:
        h = hosts[name]
        if name == me or name in seen:
            continue
        seen.add(name)
        print("\x1f".join([name, h.get("user") or h.get("ssh_user") or "", h.get("tailnet") or ""]))
PY
}
