#!/usr/bin/env bash
# test_power_cap.sh — the power-cap door (bin/fleet/power-cap.sh) against a fake sysfs root.
#
# Nothing real is touched: the powercap root, the hwmon root, the config and the host name are fixtures.
#
#   · status reads PL1/PL2, the live watts (from two energy_uj readings), the temperature and the home's value
#   · the home's value is read in both yaml forms, and only for this host
#   · apply writes the home's limits into the fake zone; --dry-run writes nothing; no home value writes nothing
#   · drift is silent when the limits match and names the difference when they do not
#   · an AMD zone with an energy counter and no limit file: status says plainly nothing can be set, apply exits 0
#   · ryzenadj is the road when there is no limit file and the tool exists (a stub records its arguments)
#   · an unwritable limit asks for root (exit 3), a missing powercap root says so and exits 0
#   · install prints one sudo command carrying the unit inline: values baked in, nothing root runs or reads is
#     user-writable, and a ryzenadj that a user can replace is refused
#
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOOR="$HERE/../power-cap.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ymir-power-cap.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2:-}"; }
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

export POWER_CAP_SAMPLE=0 POWER_CAP_HOST=alpha POWER_CAP_HWMON="$TMP/hwmon"
CONF="$TMP/power-cap.yaml"; export POWER_CAP_CONFIG="$CONF"
cat >"$CONF" <<'EOF'
# a fixture, not a real machine
hosts:
  beta: { pl1_w: 15, pl2_w: 20 }
  alpha:
    pl1_w: 35
    pl2_w: 50
  gamma: { pl1_w: 60 }
EOF

mk_intel() {  # <root>: an Intel package zone, limits 85 / 130 W
  local z="$1/intel-rapl:0"; mkdir -p "$z"
  printf 'package-0\n' >"$z/name"
  printf 'long_term\n' >"$z/constraint_0_name";  printf '85000000' >"$z/constraint_0_power_limit_uw"
  printf 'short_term\n' >"$z/constraint_1_name"; printf '130000000' >"$z/constraint_1_power_limit_uw"
  printf '1000000' >"$z/energy_uj"; printf '262143328850' >"$z/max_energy_range_uj"
}
mk_hwmon() { mkdir -p "$TMP/hwmon/hwmon0"; printf 'coretemp\n' >"$TMP/hwmon/hwmon0/name"; printf '77000' >"$TMP/hwmon/hwmon0/temp1_input"; printf '71000' >"$TMP/hwmon/hwmon0/temp2_input"; }
mk_hwmon

# ── Intel: status ─────────────────────────────────────────────────────────────
R="$TMP/intel"; mkdir -p "$R"; mk_intel "$R"; export POWER_CAP_SYSFS="$R"
out="$("$DOOR" status --json)"
has "$out" '"pl1_w":85.0' && has "$out" '"pl2_w":130.0' && has "$out" '"road":"powercap"' && ok "status reads PL1 85 W, PL2 130 W on the powercap road" || bad "status reads the limits" "$out"
has "$out" '"temp_c":77' && ok "status names the hottest CPU sensor" || bad "temperature" "$out"
has "$out" '"home_pl1_w":35' && has "$out" '"home_pl2_w":50' && ok "the home's value is read for this host only (block form)" || bad "home value" "$out"
out="$(POWER_CAP_HOST=beta "$DOOR" status --json)"
has "$out" '"home_pl1_w":15' && has "$out" '"home_pl2_w":20' && ok "the flow form is read too" || bad "flow form" "$out"
out="$(POWER_CAP_HOST=delta "$DOOR" status)"
has "$out" "holds no value for 'delta'" && ok "a host the home does not list says so" || bad "no value" "$out"
# live watts: a background writer bumps energy_uj while the window sleeps
(sleep 0.3; printf '9000000' >"$R/intel-rapl:0/energy_uj") &
out="$(POWER_CAP_SAMPLE=1 "$DOOR" status --json)"; wait
w="$(printf '%s' "$out" | sed -n 's/.*"watts":\([0-9.]*\).*/\1/p')"
[ "${w%.*}" = 8 ] && ok "live watts come from the energy counter over the window (8 W)" || bad "watts" "$out"

# the MMIO view of the package is never the road, whatever the sort order of the zone names
mkdir -p "$R/intel-rapl-mmio:0"; printf 'package-0\n' >"$R/intel-rapl-mmio:0/name"
printf 'long_term\n' >"$R/intel-rapl-mmio:0/constraint_0_name"; printf '48000000' >"$R/intel-rapl-mmio:0/constraint_0_power_limit_uw"
printf 'short_term\n' >"$R/intel-rapl-mmio:0/constraint_1_name"; printf '130000000' >"$R/intel-rapl-mmio:0/constraint_1_power_limit_uw"
out="$("$DOOR" status --json)"
has "$out" '"pl1_w":85.0' && ok "the MMIO zone (48 W) is skipped: the package zone answers" || bad "mmio skipped" "$out"

# ── Intel: drift and apply ────────────────────────────────────────────────────
out="$("$DOOR" drift)"; rc=$?
[ "$rc" = 1 ] && has "$out" "PL1 is 85.0 W, the home says 35 W" && has "$out" "PL2 is 130.0 W, the home says 50 W" && ok "drift names both limits that differ from the home" || bad "drift" "rc=$rc $out"
out="$("$DOOR" apply --dry-run)"; rc=$?
[ "$rc" = 0 ] && has "$out" "would set PL1=35 W PL2=50 W" && [ "$(cat "$R/intel-rapl:0/constraint_0_power_limit_uw")" = 85000000 ] && ok "--dry-run says what it would set and writes nothing" || bad "dry-run" "rc=$rc $out"
out="$("$DOOR" apply)"; rc=$?
[ "$rc" = 0 ] && [ "$(cat "$R/intel-rapl:0/constraint_0_power_limit_uw")" = 35000000 ] && [ "$(cat "$R/intel-rapl:0/constraint_1_power_limit_uw")" = 50000000 ] && ok "apply writes 35 W and 50 W (in microwatts)" || bad "apply" "rc=$rc $out"
"$DOOR" drift >/dev/null; [ $? = 0 ] && ok "drift is silent once the limits match" || bad "drift after apply"
out="$(POWER_CAP_HOST=delta "$DOOR" apply)"; rc=$?
[ "$rc" = 0 ] && has "$out" "nothing to apply" && ok "no home value: apply writes nothing and exits 0" || bad "apply without a value" "rc=$rc $out"
out="$(POWER_CAP_HOST=gamma "$DOOR" apply)"; rc=$?
[ "$rc" = 0 ] && [ "$(cat "$R/intel-rapl:0/constraint_0_power_limit_uw")" = 60000000 ] && [ "$(cat "$R/intel-rapl:0/constraint_1_power_limit_uw")" = 50000000 ] && ok "a host with only pl1_w sets only PL1" || bad "pl1 only" "rc=$rc $out"

# ── an unwritable limit asks for root ─────────────────────────────────────────
if [ "$(id -u)" != 0 ]; then
  R2="$TMP/ro"; mkdir -p "$R2"; mk_intel "$R2"; chmod a-w "$R2/intel-rapl:0/constraint_0_power_limit_uw" "$R2/intel-rapl:0/constraint_1_power_limit_uw"
  out="$(POWER_CAP_SYSFS="$R2" "$DOOR" apply 2>&1)"; rc=$?
  [ "$rc" = 3 ] && has "$out" "sudo" && has "$out" "power-cap.sh install" && ! has "$out" "sudo /" && ok "an unwritable limit exits 3 and points at install, never at sudo on the script" || bad "unwritable" "rc=$rc $out"
  out="$(POWER_CAP_SYSFS="$R2" "$DOOR" status)"
  has "$out" "not writable by this user" && ok "status says the limits are readable but not writable" || bad "status unwritable" "$out"
fi

# ── AMD: an energy counter and no limit file ──────────────────────────────────
R3="$TMP/amd"; mkdir -p "$R3/amd-rapl:0"; printf 'package-0\n' >"$R3/amd-rapl:0/name"; printf '5000000' >"$R3/amd-rapl:0/energy_uj"
export POWER_CAP_RYZENADJ="$TMP/no-such-ryzenadj"
out="$(POWER_CAP_SYSFS="$R3" "$DOOR" status)"; rc=$?
[ "$rc" = 0 ] && has "$out" "exposes no writable CPU power limit" && has "$out" "still reports the temperature" && ok "AMD without a limit file: status says plainly nothing can be set, exit 0" || bad "amd status" "rc=$rc $out"
out="$(POWER_CAP_SYSFS="$R3" "$DOOR" apply)"; rc=$?
[ "$rc" = 0 ] && has "$out" "nothing was set" && ok "AMD without a limit file: apply says so and exits 0" || bad "amd apply" "rc=$rc $out"
POWER_CAP_SYSFS="$R3" "$DOOR" drift >/dev/null; [ $? = 0 ] && ok "no road, no drift" || bad "amd drift"

# ── AMD: ryzenadj ─────────────────────────────────────────────────────────────
STUB="$TMP/ryzenadj"; printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/ryzen.args"\n' "$TMP" >"$STUB"; chmod +x "$STUB"
out="$(POWER_CAP_SYSFS="$R3" POWER_CAP_RYZENADJ="$STUB" "$DOOR" apply)"; rc=$?
args="$(cat "$TMP/ryzen.args" 2>/dev/null)"
[ "$rc" = 0 ] && has "$args" "--stapm-limit=35000" && has "$args" "--slow-limit=35000" && has "$args" "--fast-limit=50000" && ok "ryzenadj road: 35 W sustained, 50 W burst, in milliwatts" || bad "ryzenadj" "rc=$rc $out / $args"

# ── no powercap root / not Linux ──────────────────────────────────────────────
out="$(POWER_CAP_SYSFS="$TMP/none" "$DOOR" status)"; rc=$?
[ "$rc" = 0 ] && has "$out" "exposes no writable CPU power limit" && ok "a missing powercap root says so and exits 0" || bad "no root" "rc=$rc $out"

# ── install and unit ──────────────────────────────────────────────────────────
export POWER_CAP_SYSFS="$R"
unit="$("$DOOR" unit)"
has "$unit" "Type=oneshot" && has "$unit" "WantedBy=multi-user.target" && has "$unit" "echo 35000000 >$R/intel-rapl:0/constraint_0_power_limit_uw" && has "$unit" "echo 50000000 >$R/intel-rapl:0/constraint_1_power_limit_uw" && ok "the unit carries this machine's values" || bad "unit" "$unit"
rest="${unit//$R/SYSFS}"   # the fixture sysfs may itself sit under $HOME
has "$rest" "power-cap.sh" || has "$rest" "Environment=" || has "$rest" "$HOME/" || has "$rest" "$CONF" && bad "root must run and read nothing of the user's" "$unit" || ok "the unit runs and reads no file of the user's"
has "$unit" "alpha" && bad "the unit must not name a machine" || ok "the unit names no machine"
printf '1' >"$R/intel-rapl:0/constraint_0_power_limit_uw"
while IFS= read -r line; do
  case "$line" in ExecStart=*) line="${line#*-c \"}"; /bin/sh -c "${line%\"}" ;; esac
done <<<"$unit"
[ "$(cat "$R/intel-rapl:0/constraint_0_power_limit_uw")" = 35000000 ] && ok "the unit's own command sets the limit" || bad "ExecStart" "$unit"
out="$("$DOOR" install)"; rc=$?
if command -v systemctl >/dev/null 2>&1; then
  cmd="$(printf '%s\n' "$out" | grep '| sudo tee ')"
  [ "$rc" = 0 ] && has "$cmd" "systemctl restart ymir-power-cap.service" && ! has "$cmd" "sudo install" && ok "install prints the one sudo command, with no temporary file" || bad "install" "rc=$rc $out"
  [ "$(eval "${cmd%% | sudo tee *}")" = "$unit" ] && ok "the command writes exactly the unit text" || bad "inline unit" "$cmd"
else
  has "$out" "no systemd" && ok "install without systemd says so" || bad "install no systemd" "$out"
fi
out="$(POWER_CAP_HOST=delta "$DOOR" unit 2>&1)"
has "$out" "holds no value" && ! has "$out" "ExecStart" && ok "no home value: no unit" || bad "unit without a value" "$out"
if [ "$(id -u)" != 0 ]; then
  out="$(POWER_CAP_SYSFS="$R3" POWER_CAP_RYZENADJ="$STUB" "$DOOR" unit 2>&1)"
  has "$out" "not owned by root alone" && ! has "$out" "ExecStart" && ok "a ryzenadj a user can replace is never seated" || bad "user ryzenadj" "$out"
fi
rootbin="$(readlink -f "$(type -P true)")"
out="$(POWER_CAP_SYSFS="$R3" POWER_CAP_RYZENADJ="$rootbin" "$DOOR" unit 2>&1)"
has "$out" "ExecStart=$rootbin --stapm-limit=35000 --slow-limit=35000 --fast-limit=50000" && ok "a root-owned ryzenadj is seated with the values" || bad "root ryzenadj" "$out"
"$DOOR" bogus >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown verb exits 2" || bad "usage"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
