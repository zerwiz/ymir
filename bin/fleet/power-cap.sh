#!/usr/bin/env bash
# power-cap.sh — the house's door for a machine's CPU power limit (RAPL PL1 / PL2).
#
# A laptop part whose firmware leaves its package limit at 85-130 W lives at 90 °C with the fans at the stop, and the
# governor then holds work "for heat" when the cause is the cap. This door reads the limits and the live watts, applies
# the value the HOME holds for THIS machine, and prints the one command that seats a boot unit applying it again.
# Nothing in the public repository names a machine: the values live in $YMIR_HOME/config/power-cap.yaml.
#
#   bin/fleet/power-cap.sh status [--json]    the package's limits, the live watts (energy_uj over a short window), the
#                                             temperature, and the home's value for this machine
#   bin/fleet/power-cap.sh apply [--dry-run]  write the home's limits for this machine (needs root; says so when not)
#   bin/fleet/power-cap.sh install            print the one sudo command that seats the boot unit (never stores a password)
#   bin/fleet/power-cap.sh unit               print the unit text
#   bin/fleet/power-cap.sh drift              exit 0 when the limits match the home (or nothing is asked, or nothing can be
#                                             set); exit 1 and one line when they drift — Eir reads this
#
# config/power-cap.yaml (in the home):
#   hosts:
#     <host>: { pl1_w: 35, pl2_w: 50 }        # or pl1_w / pl2_w on their own lines under <host>:
#
# Roads, in order: Linux powercap with a limit file (intel-rapl, and any AMD kernel that exposes the same zone); then
# ryzenadj when installed (AMD). Where no writable limit exists the door says so plainly and exits 0 — the governor
# still reports the temperature. Any other platform says so and exits 0.
#
# Test seams: POWER_CAP_SYSFS (the powercap root, default /sys/class/powercap), POWER_CAP_HWMON, POWER_CAP_CONFIG,
# POWER_CAP_HOST, POWER_CAP_SAMPLE (seconds of the watt window, default 1), POWER_CAP_RYZENADJ (default: ryzenadj).
#
# Exit: 0 ok / nothing to do · 1 drift (drift) or a write that failed · 2 usage · 3 not root (apply)

# card:
#   id: fleet-power-cap
#   name: Power-cap door
#   does: read a machine's CPU power limit and live watts, and set the limit the home holds for it
#   when: the machine runs hot; fans at the stop; governor holds for heat; set the CPU power limit; RAPL; PL1 PL2
#   run: bin/fleet/power-cap.sh status
#   effect: read, write
#   test: bin/fleet/tests/test_power_cap.sh
#   reason: a hot laptop was cooled by a hand-made unit; the cap belongs to the house, with its value in the home and Eir watching it drift
# end card
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SYSFS="${POWER_CAP_SYSFS:-/sys/class/powercap}"
HOST="${POWER_CAP_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}"
SAMPLE="${POWER_CAP_SAMPLE:-1}"
RYZEN="${POWER_CAP_RYZENADJ:-ryzenadj}"
UNIT_NAME=ymir-power-cap.service

home_dir() {  # the home through the one resolver (bin/vault/hoard-lib.sh), never a guessed path
  local h=""
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && ymir_home_root h 2>/dev/null
  printf '%s' "$h"
}
CONF="${POWER_CAP_CONFIG:-$(home_dir)/config/power-cap.yaml}"

uw_to_w() { awk -v u="${1:-0}" 'BEGIN{printf "%.1f", u/1000000}'; }
w_to_uw() { awk -v w="$1" 'BEGIN{printf "%.0f", w*1000000}'; }
w_to_mw() { awk -v w="$1" 'BEGIN{printf "%.0f", w*1000}'; }
num_ok()  { case "${1:-}" in ''|*[!0-9.]*|*.*.*) return 1 ;; esac; }

# want <key> → this machine's value from the home ("" when none)
want() {
  # The root boot unit gets its values as environment (POWER_CAP_PL1_W / POWER_CAP_PL2_W) so it never reads a
  # user-writable file: those win over the home file (LPE fix, judge item 1 of 2026-12-15).
  case "$1" in
    pl1_w) [ -n "${POWER_CAP_PL1_W:-}" ] && { printf '%s' "$POWER_CAP_PL1_W"; return 0; } ;;
    pl2_w) [ -n "${POWER_CAP_PL2_W:-}" ] && { printf '%s' "$POWER_CAP_PL2_W"; return 0; } ;;
  esac
  [ -f "$CONF" ] || return 0
  awk -v host="$HOST" -v key="$1" '
    function val(s,   m) {
      if (match(s, key "[ \t]*:[ \t]*[0-9.]+")) { m = substr(s, RSTART, RLENGTH); sub(/^[^:]*:[ \t]*/, "", m); return m }
      return ""
    }
    /^[ \t]*#/ { next }
    $0 ~ "^[ \t]*" host "[ \t]*:" {
      if ($0 ~ /\{/) { v = val($0); if (v != "") { print v; exit } }
      inhost = 1; ind = match($0, /[^ \t]/); next
    }
    inhost {
      i = match($0, /[^ \t]/)
      if (i && i <= ind) { inhost = 0 } else { v = val($0); if (v != "") { print v; exit } }
    }
  ' "$CONF"
}

# the package zone: the top-level zone named package-N, else the first top-level zone. The MMIO view of the package
# (intel-rapl-mmio:N) is another window on the same part with its own limits and no readable counter: never the road.
package_zone() {
  local z n first=""
  for z in "$SYSFS"/*:[0-9]; do
    [ -d "$z" ] || continue
    case "$(basename "$z")" in *mmio*) continue ;; esac
    [ -n "$first" ] || first="$z"
    n="$(cat "$z/name" 2>/dev/null)"
    case "$n" in package-*) printf '%s' "$z"; return 0 ;; esac
  done
  [ -n "$first" ] && printf '%s' "$first"
  [ -n "$first" ]
}
# constraint <zone> <long_term|short_term> → prints constraint_N
constraint() {
  local z="$1" name="$2" f
  for f in "$z"/constraint_*_name; do
    [ -f "$f" ] || continue
    [ "$(cat "$f" 2>/dev/null)" = "$name" ] && { basename "$f" _name; return 0; }
  done
  return 1
}

cpu_temp_c() {
  local best="" f t
  for f in "${POWER_CAP_HWMON:-/sys/class/hwmon}"/hwmon*/temp*_input; do
    [ -f "$f" ] || continue
    case "$(cat "$(dirname "$f")/name" 2>/dev/null)" in coretemp|k10temp|zenpower|cpu_thermal) ;; *) continue ;; esac
    t="$(cat "$f" 2>/dev/null)"; num_ok "$t" || continue
    best="$(awk -v a="${best:-0}" -v b="$t" 'BEGIN{print (b>a)?b:a}')"
  done
  [ -n "$best" ] && awk -v t="$best" 'BEGIN{printf "%.0f", t/1000}'
  return 0
}

live_watts() {  # <zone> → watts over a short window; empty when energy_uj is unreadable
  local e="$1/energy_uj" a b m
  a="$(cat "$e" 2>/dev/null)" || return 0; num_ok "$a" || return 0
  sleep "$SAMPLE"
  b="$(cat "$e" 2>/dev/null)"; num_ok "$b" || return 0
  m="$(cat "$1/max_energy_range_uj" 2>/dev/null || echo 0)"; num_ok "$m" || m=0
  awk -v a="$a" -v b="$b" -v s="$SAMPLE" -v m="$m" 'BEGIN{if (s<=0) exit; d=b-a; if (d<0 && m>0) d+=m; if (d<0) exit; printf "%.1f", d/1000000/s}'
}

ryzen_present() { command -v "$RYZEN" >/dev/null 2>&1; }
platform_ok() { [ "$(uname -s 2>/dev/null)" = Linux ] || [ -n "${POWER_CAP_SYSFS:-}" ]; }

# read_state sets Z (zone, may be energy-only) PL1 PL2 (watts) WRITABLE (yes|no) ROAD (powercap|ryzenadj|none)
read_state() {
  Z=""; PL1=""; PL2=""; WRITABLE=no; ROAD=none
  local c v
  if Z="$(package_zone)"; then
    if c="$(constraint "$Z" long_term)"; then
      v="$(cat "$Z/${c}_power_limit_uw" 2>/dev/null)"; num_ok "$v" && PL1="$(uw_to_w "$v")"
      [ -w "$Z/${c}_power_limit_uw" ] && WRITABLE=yes
    fi
    if c="$(constraint "$Z" short_term)"; then
      v="$(cat "$Z/${c}_power_limit_uw" 2>/dev/null)"; num_ok "$v" && PL2="$(uw_to_w "$v")"
      [ -w "$Z/${c}_power_limit_uw" ] && WRITABLE=yes
    fi
    [ -n "$PL1$PL2" ] && ROAD=powercap
    # a zone with an energy counter and no limit file (an AMD kernel's read-only zone) is a reading, not a road
  else
    Z=""
  fi
  if [ "$ROAD" = none ] && ryzen_present; then ROAD=ryzenadj; WRITABLE=yes; fi
}

cmd_status() {
  local json=0; [ "${1:-}" = --json ] && json=1
  platform_ok || { echo "power-cap: not Linux — no RAPL limit to read here (nothing to do)"; return 0; }
  read_state
  local w="" t h1 h2 vendor
  [ -n "$Z" ] && w="$(live_watts "$Z")"
  t="$(cpu_temp_c)"; h1="$(want pl1_w)"; h2="$(want pl2_w)"
  if [ "$json" = 1 ]; then
    printf '{"host":"%s","road":"%s","writable":%s,"pl1_w":%s,"pl2_w":%s,"watts":%s,"temp_c":%s,"home_pl1_w":%s,"home_pl2_w":%s}\n' \
      "$HOST" "$ROAD" "$([ "$WRITABLE" = yes ] && echo true || echo false)" "${PL1:-null}" "${PL2:-null}" "${w:-null}" "${t:-null}" "${h1:-null}" "${h2:-null}"
    return 0
  fi
  vendor="$(awk -F: '/vendor_id/{gsub(/ /,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null)"
  echo "power-cap[1]{host,road,writable,pl1_w,pl2_w,watts,temp_c,home_pl1_w,home_pl2_w}:"
  printf '  "%s","%s","%s","%s","%s","%s","%s","%s","%s"\n' "$HOST" "$ROAD" "$WRITABLE" "${PL1:--}" "${PL2:--}" "${w:--}" "${t:--}" "${h1:--}" "${h2:--}"
  if [ "$ROAD" = none ]; then
    echo "power-cap: this machine${vendor:+ ($vendor)} exposes no writable CPU power limit${w:+ (it reports ${w} W live)} — nothing can be set here; the governor still reports the temperature"
  elif [ "$WRITABLE" = no ]; then
    echo "power-cap: the limits are readable but not writable by this user (run as root to apply)"
  fi
  [ -z "$h1$h2" ] && echo "power-cap: the home holds no value for '$HOST' ($CONF) — nothing will be applied"
  return 0
}

set_powercap() {  # <long_term|short_term> <watts>
  local c f; c="$(constraint "$Z" "$1")" || return 2
  f="$Z/${c}_power_limit_uw"
  [ -f "$f" ] || return 2
  printf '%s' "$(w_to_uw "$2")" >"$f" 2>/dev/null
}

cmd_apply() {
  local dry=0 h1 h2 rc=0; [ "${1:-}" = --dry-run ] && dry=1
  platform_ok || { echo "power-cap: not Linux — no RAPL limit to set here (nothing to do)"; return 0; }
  h1="$(want pl1_w)"; h2="$(want pl2_w)"
  if [ -z "$h1$h2" ]; then echo "power-cap: the home holds no value for '$HOST' ($CONF) — nothing to apply"; return 0; fi
  read_state
  if [ "$ROAD" = none ]; then
    echo "power-cap: this machine exposes no writable CPU power limit (no powercap limit file, no ryzenadj) — nothing was set; the governor still reports the temperature"
    return 0
  fi
  if [ "$dry" = 1 ]; then
    echo "power-cap: would set ${h1:+PL1=$h1 W }${h2:+PL2=$h2 W }on '$HOST' via $ROAD (now PL1=${PL1:--} PL2=${PL2:--})"; return 0
  fi
  if [ "$ROAD" = powercap ] && [ "$WRITABLE" = no ]; then
    echo "power-cap: the limits are not writable by this user — run: sudo $ROOT/bin/fleet/power-cap.sh apply" >&2; return 3
  fi
  case "$ROAD" in
    powercap)
      if [ -n "$h1" ]; then set_powercap long_term "$h1" || { echo "power-cap: PL1 write failed" >&2; rc=1; }; fi
      if [ -n "$h2" ]; then set_powercap short_term "$h2" || { echo "power-cap: PL2 write failed" >&2; rc=1; }; fi ;;
    ryzenadj)
      # AMD: stapm and slow are the sustained limit, fast the short burst (milliwatts)
      local args=()
      [ -n "$h1" ] && args+=("--stapm-limit=$(w_to_mw "$h1")" "--slow-limit=$(w_to_mw "$h1")")
      [ -n "$h2" ] && args+=("--fast-limit=$(w_to_mw "$h2")")
      "$RYZEN" "${args[@]}" >/dev/null 2>&1 || { echo "power-cap: ryzenadj refused the limits (it needs root and a supported APU)" >&2; rc=1; } ;;
  esac
  [ "$rc" = 0 ] && echo "power-cap: set ${h1:+PL1=$h1 W }${h2:+PL2=$h2 W }on '$HOST' via $ROAD"
  return "$rc"
}

differs() { awk -v a="$1" -v b="$2" 'BEGIN{d=a-b; exit !(d>0.5||d<-0.5)}'; }

cmd_drift() {
  platform_ok || return 0
  local h1 h2 why=""; h1="$(want pl1_w)"; h2="$(want pl2_w)"
  [ -n "$h1$h2" ] || return 0
  read_state
  [ "$ROAD" = powercap ] || return 0   # no read-back through ryzenadj, and no road means nothing can drift
  if [ -n "$h1" ] && [ -n "$PL1" ] && differs "$PL1" "$h1"; then why="PL1 is ${PL1} W, the home says ${h1} W"; fi
  if [ -n "$h2" ] && [ -n "$PL2" ] && differs "$PL2" "$h2"; then why="${why:+$why; }PL2 is ${PL2} W, the home says ${h2} W"; fi
  [ -z "$why" ] && return 0
  echo "$why (fix: sudo $ROOT/bin/fleet/power-cap.sh apply)"
  return 1
}

cmd_unit() {
  local door="${1:-/usr/local/lib/ymir/power-cap.sh}" h1 h2 env=""
  h1="$(want pl1_w)"; h2="$(want pl2_w)"
  [ -n "$h1" ] && env+="Environment=POWER_CAP_PL1_W=${h1}\n"
  [ -n "$h2" ] && env+="Environment=POWER_CAP_PL2_W=${h2}\n"
  cat <<UNIT
[Unit]
Description=Ymir power cap: apply this machine's CPU power limit from the home
After=sysinit.target

[Service]
Type=oneshot
RemainAfterExit=yes
${env}ExecStart=${door} apply

[Install]
WantedBy=multi-user.target
UNIT
}

# install-root — run ONCE as root by the operator's sudo line. Everything the root unit executes sits in a
# root-owned place (the door is copied to /usr/local/lib/ymir, 0755 root:root) and the values are written into
# the root-owned unit as numbers, so no user-writable file is ever executed or read at boot (LPE fix).
cmd_install_root() {
  local h1="" h2=""
  [ "$(id -u)" = 0 ] || { echo "power-cap: install-root needs root (run the printed sudo line)" >&2; return 3; }
  while [ $# -gt 0 ]; do
    case "$1" in
      --pl1) h1="${2:-}"; shift 2 ;;
      --pl2) h2="${2:-}"; shift 2 ;;
      *) echo "power-cap: install-root: unknown argument $1" >&2; return 2 ;;
    esac
  done
  num_ok "$h1" 2>/dev/null || h1=""; num_ok "$h2" 2>/dev/null || h2=""
  [ -n "$h1$h2" ] || { echo "power-cap: install-root needs --pl1 <W> and/or --pl2 <W>" >&2; return 2; }
  platform_ok || { echo "power-cap: not Linux — no boot unit to seat here (nothing to do)"; return 0; }
  command -v systemctl >/dev/null 2>&1 || { echo "power-cap: no systemd here — nothing to install"; return 0; }
  install -d -m 0755 /usr/local/lib/ymir
  install -m 0755 -o root -g root "$0" /usr/local/lib/ymir/power-cap.sh
  {
    printf '[Unit]\nDescription=Ymir power cap: apply this machine\x27s CPU power limit\nAfter=sysinit.target\n\n[Service]\nType=oneshot\nRemainAfterExit=yes\n'
    [ -n "$h1" ] && printf 'Environment=POWER_CAP_PL1_W=%s\n' "$h1"
    [ -n "$h2" ] && printf 'Environment=POWER_CAP_PL2_W=%s\n' "$h2"
    printf 'ExecStart=/usr/local/lib/ymir/power-cap.sh apply\n\n[Install]\nWantedBy=multi-user.target\n'
  } > /etc/systemd/system/$UNIT_NAME
  chmod 0644 /etc/systemd/system/$UNIT_NAME
  systemctl daemon-reload
  systemctl enable --now $UNIT_NAME
  echo "power-cap: the root unit is installed (root-owned door /usr/local/lib/ymir/power-cap.sh, values in the unit)"
  return 0
}

cmd_install() {
  platform_ok || { echo "power-cap: not Linux — no boot unit to seat here (nothing to do)"; return 0; }
  command -v systemctl >/dev/null 2>&1 || { echo "power-cap: no systemd here — nothing to install"; return 0; }
  local h1 h2; h1="$(want pl1_w)"; h2="$(want pl2_w)"
  [ -n "$h1$h2" ] || { echo "power-cap: the home holds no value for '$HOST' ($CONF) — fill it first, then install"; return 0; }
  echo "power-cap: run this once as root (the door never stores a password). It copies the door to a root-owned"
  echo "  place and writes the values into the root-owned unit, so nothing user-writable runs or is read at boot:"
  printf '  sudo %s install-root' "$ROOT/bin/fleet/power-cap.sh"
  [ -n "$h1" ] && printf " --pl1 '%s'" "$h1"
  [ -n "$h2" ] && printf " --pl2 '%s'" "$h2"
  echo
  [ -f "/etc/systemd/system/$UNIT_NAME" ] && echo "power-cap: a unit by this name is already seated; the line above replaces it"
  return 0
}


case "${1:-}" in
  status) shift; cmd_status "$@" ;;
  apply) shift; cmd_apply "$@" ;;
  install) cmd_install ;;
  install-root) shift; cmd_install_root "$@" ;;
  unit) cmd_unit ;;
  drift) cmd_drift ;;
  -h|--help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
  *) echo "power-cap: unknown verb $1 (status | apply | install | install-root | unit | drift)" >&2; exit 2 ;;
esac
