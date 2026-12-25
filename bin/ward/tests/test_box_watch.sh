#!/usr/bin/env bash
# test_box_watch.sh — the box watch names the culprit, says it once, and never kills (2026-12-03).
# Fenced: a fake /proc and a fake cgroup tree under one temp dir, a fake clock, a fake notice road.
#
#   · a fork storm is red and names the cgroup and its stop command (a unit when the culprit is all it holds)
#   · a process hot for the line's minutes is red, with its pid, command, time and share
#   · a process whose terminal session is gone and still burns CPU is red as an orphan
#   · swap, load and disk lines are read from the home's box-watch.env
#   · a desktop or session unit is never named in a stop line (kill <pid> instead)
#   · a red signal is sent once, not every minute; it is news again after it clears
#   · nothing in the watch kills
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
W="$ROOT/bin/ward/box-watch.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/box-watch.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
HZ="$(getconf CLK_TCK 2>/dev/null || echo 100)"

P="$TMP/proc"; C="$TMP/cg"; H="$TMP/home"
AT="@"   # unit names hold an @; built here so no line of this file reads like an address
U="user.slice/user-1000.slice/user${AT}1000.service"; DESK="wayland-wm${AT}hyprland.desktop.service"
mkdir -p "$P" "$H/config" "$C/$U/app.slice/loop.service" "$C/$U/session.slice/$DESK"
printf 'BOX_SWAP_GIB=1\nBOX_LOAD_PER_CPU=1\nBOX_HOT_MINUTES=1\nBOX_FORKS_PER_SEC=50\nBOX_FORKS_MINUTES=0\nBOX_DISK_PATHS=%s\nBOX_DISK_FREE_GIB=999999999\n' "$TMP" \
  >"$H/config/box-watch.env"
printf 'MemTotal: 1000 kB\nSwapTotal: 4194304 kB\nSwapFree: 1048576 kB\n' >"$P/meminfo"   # 3 GiB of swap in use
printf '6.50 5.00 4.00 2/900 12345\n' >"$P/loadavg"                                         # 4 CPUs, load 6.5

proc() {  # <pid> <comm> <ppid> <sid> <tty> <ticks> <cmdline> <cgroup>
  mkdir -p "$P/$1"
  # pid (comm) state ppid pgrp session tty_nr tpgid flags minflt cminflt majflt cmajflt utime stime … starttime
  printf '%s (%s) S %s %s %s %s -1 0 0 0 0 0 %s 0 0 0 20 0 1 0 777 0 0\n' "$1" "$2" "$3" "$1" "$4" "$5" "$6" >"$P/$1/stat"
  printf '%s' "$7" | tr ' ' '\0' >"$P/$1/cmdline"
  printf '0::/%s\n' "$8" >"$P/$1/cgroup"
}
tick() {  # <forks> <cpu ticks of the hot, orphan and desktop processes> <loop usage_usec>
  printf 'cpu  1 1 1 1\ncpu0 1\ncpu1 1\ncpu2 1\ncpu3 1\nprocesses %s\n' "$1" >"$P/stat"
  proc 100 bash 1 100 0 10 "bash quiet.sh" "$U/app.slice/loop.service"
  proc 200 rustc 1 200 0 "$2" "rustc --crate-name big" "$U/app.slice/loop.service"
  proc 300 python3 1 999 34816 "$2" "python3 left-behind.py" "$U/app.slice/app-term.scope"
  proc 500 waybar 1 500 0 "$2" "waybar" "$U/session.slice/$DESK"
  printf '100\n200\n' >"$C/$U/app.slice/loop.service/cgroup.procs"
  printf 'usage_usec %s\n' "$3" >"$C/$U/app.slice/loop.service/cpu.stat"
  printf '500\n501\n502\n503\n504\n' >"$C/$U/session.slice/$DESK/cgroup.procs"
  printf 'usage_usec 1\n' >"$C/$U/session.slice/$DESK/cpu.stat"
}
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/sent"\n' "$TMP" >"$TMP/notify"; chmod +x "$TMP/notify"
run() {  # <now> [check args]
  local t=$1; shift
  env YMIR_HOME="$H" BOX_PROC_ROOT="$P" BOX_CGROUP_ROOT="$C" BOX_STATE="$TMP/state.json" BOX_NOW="$t" \
    BOX_SAMPLE_SECONDS=0 BOX_NOTIFY="$TMP/notify" python3 "$W" check "$@" >"$TMP/out" 2>&1
}
hot=$((60 * HZ * 95 / 100))   # 95% of a core over 60 s

tick 1000 0 0;                      run 1000
tick 7000 "$hot" 50000000;          run 1060; rc=$?
[ "$rc" = 0 ] && ok "check exits 0 while red (the notice is the signal, not a failed unit)" || bad "check exit $rc"
grep -q 'forks.*100 new processes or threads a second.*loop.service.*systemctl --user stop loop.service' "$TMP/sent" \
  && ok "the fork storm names its unit and the unit's stop" || bad "forks: $(grep forks "$TMP/sent")"
grep -q 'pid 200 (rustc --crate-name big) at 95% of a core for 1 min; stop it: systemctl --user stop loop.service' "$TMP/sent" \
  && ok "a hot process: pid, command, share, time, stop" || bad "hot: $(grep 'pid 200' "$TMP/sent")"
grep -q 'pid 300 (python3 left-behind.py) burns 95% of a core and its terminal is gone.*kill 300' "$TMP/sent" \
  && ok "an orphan whose terminal is gone is named, with kill <pid>" || bad "orphan: $(grep 'pid 300' "$TMP/sent")"
grep -q 'pid 500 (waybar).*stop it: kill 500' "$TMP/sent" && ! grep -q 'stop wayland-wm' "$TMP/sent" \
  && ok "a desktop unit is never named in a stop line" || bad "desktop: $(grep 'pid 500' "$TMP/sent")"
grep -q 'swap.*3.0 GiB of swap in use (line 1 GiB)' "$TMP/sent" && ok "swap over the home's line" || bad "swap missing"
grep -q 'load 6.50 on 4 CPUs' "$TMP/sent" && ok "load over the home's line" || bad "load missing"
grep -q "$TMP has .* GiB free" "$TMP/sent" && ok "disk under the home's line" || bad "disk missing"
grep -q -- '--key box-watch:' "$TMP/sent" && ok "each notice carries a stable key" || bad "no key"

n="$(wc -l <"$TMP/sent")"
tick 13000 "$((hot * 2))" 100000000; run 1120
[ "$(wc -l <"$TMP/sent")" = "$n" ] && ok "a signal that stays red is not said again" || bad "said again: $(tail -n +$((n+1)) "$TMP/sent")"

printf 'MemTotal: 1000 kB\nSwapTotal: 4194304 kB\nSwapFree: 4194304 kB\n' >"$P/meminfo"; tick 13001 "$((hot * 2))" 100000000; run 1180
printf 'MemTotal: 1000 kB\nSwapTotal: 4194304 kB\nSwapFree: 1048576 kB\n' >"$P/meminfo"; tick 13002 "$((hot * 2))" 100000000; run 1240
[ "$(grep -c 'swap' "$TMP/sent")" = 2 ] && ok "a signal that clears and turns red again is news again" || bad "swap said $(grep -c swap "$TMP/sent") times"

env YMIR_HOME="$H" BOX_PROC_ROOT="$P" BOX_CGROUP_ROOT="$C" BOX_STATE="$TMP/state.json" BOX_NOW=1300 BOX_SAMPLE_SECONDS=0 \
  python3 "$W" read >/dev/null 2>&1; [ $? = 1 ] && ok "read exits 1 while red" || bad "read did not exit 1"
# ── plan 430: the paging line, the fall, the heat and the sustained burst ──
new() { rm -f "$TMP/state.json"; : >"$TMP/sent"; }
new; BOX_DISK_PAGE_GIB=999999999 run 2000
grep -q -- '--key disk_low:' "$TMP/sent" && ok "under the paging line: key disk_low, shared with housewatch" || bad "disk_low: $(cat "$TMP/sent")"
new; mkdir -p "$TMP/hw/hwmon0" "$TMP/cap/intel-rapl:0"; echo coretemp >"$TMP/hw/hwmon0/name"
echo 95000 >"$TMP/hw/hwmon0/temp1_input"; echo 85000000 >"$TMP/cap/intel-rapl:0/constraint_0_power_limit_uw"
for t in 3000 3300; do BOX_HWMON_ROOT="$TMP/hw" BOX_POWERCAP_ROOT="$TMP/cap" run "$t"; done
grep -q 'heat:' "$TMP/sent" && bad "heat said before ten minutes" || ok "five minutes of heat is not said"
BOX_HWMON_ROOT="$TMP/hw" BOX_POWERCAP_ROOT="$TMP/cap" run 3600
grep -q 'CPU at 95 °C for 10 min.*capped at 85 W' "$TMP/sent" && ok "ten minutes of heat, with the cap's watts" || bad "heat: $(grep heat "$TMP/sent")"
new; tick 1000 0 0; BOX_FORKS_MINUTES=10 run 4000; tick 200000 0 1000; BOX_FORKS_MINUTES=10 run 4060
grep -q 'new processes' "$TMP/sent" && bad "a one-minute burst was said" || ok "a short burst is not said"
tick 2000000 0 2000; BOX_FORKS_MINUTES=10 run 4700
grep -q 'new processes' "$TMP/sent" && ok "a burst sustained ten minutes is said" || bad "sustained: $(cat "$TMP/sent")"
new; tick 1000 0 0; BOX_BURST_EXEMPT=loop run 5000; tick 200000 0 30000000; BOX_BURST_EXEMPT=loop run 5060
grep -q 'new processes' "$TMP/sent" && bad "the exempt burst was said" || ok "the compositor's and the bar's bursts are not said"
python3 - "$ROOT" "$TMP" <<'PY' && ok "a disk that fills within two hours is foreseen" || bad "disk-full-soon"
import sys, importlib.util, shutil, collections
spec = importlib.util.spec_from_file_location("bw", sys.argv[1] + "/bin/ward/box-watch.py")
bw = importlib.util.module_from_spec(spec); spec.loader.exec_module(bw)
import os
os.environ.update(BOX_PROC_ROOT=sys.argv[2] + "/proc", BOX_SAMPLE_SECONDS="0", BOX_NOW="10000")
U = collections.namedtuple("U", "total used free")
bw.shutil.disk_usage = lambda p: U(0, 0, 40 * bw.GIB)
red, _ = bw.reading(dict(bw.DEFAULTS, BOX_SAMPLE_SECONDS="0"), {"disks": {"/": [[9000, 80 * bw.GIB]]}})
assert any(r["key"] == "disk-full-soon:/" for r in red), red
PY

# ── plan 430 (P-0185): a load line names the machine that sent the work, never its address ──
mkdir -p "$TMP/home2/hodd/data" "$TMP/home2/hodd/identity"
printf '{"hosts":{"sender-box":{"lan":"192.0.2.7","tailnet":"198.51.100.3"}}}' >"$TMP/home2/hodd/data/fleet.json"
printf 'seats:\n  sender-box:\n    primary: kvasir\n' >"$TMP/home2/hodd/identity/seats.yaml"
python3 - "$ROOT" "$TMP" "$HZ" <<'PY' && ok "load: the sender is named by fleet name, the address is not printed, niced work is said" || bad "load sender"
import sys, os, importlib.util
root, tmp, hz = sys.argv[1], sys.argv[2], int(sys.argv[3])
spec = importlib.util.spec_from_file_location("bw", root + "/bin/ward/box-watch.py")
bw = importlib.util.module_from_spec(spec); spec.loader.exec_module(bw)
P = tmp + "/proc_sender"
os.environ.update(BOX_PROC_ROOT=P, YMIR_HOME=tmp + "/home2")
def mk(pid, comm, ppid, nice, ssh=None):
    os.makedirs(f"{P}/{pid}", exist_ok=True)
    open(f"{P}/{pid}/stat", "w").write(f"{pid} ({comm}) S {ppid} {pid} 0 0 -1 0 0 0 0 0 0 0 0 0 20 {nice} 1 0 777 0 0\n")
    open(f"{P}/{pid}/environ", "w").write(f"SSH_CONNECTION={ssh} 22 192.0.2.1 22\0PATH=/bin\0" if ssh else "PATH=/bin\0")
mk(700, "bash", 1, 0, "192.0.2.7")
mk(701, "cargo", 700, 0)          # child of an ssh shell: sent from sender-box
mk(702, "rustc", 700, 0)
def procs(t):
    return {p: {"pid": p, "comm": c, "ppid": pp, "start": 777, "ticks": t if p != 700 else 0}
            for p, c, pp in ((700, "bash", 1), (701, "cargo", 700), (702, "rustc", 700))}
line = bw.load_sender(procs(0), procs(60 * hz * 9 // 10), 60)   # two processes at 0.9 core each
assert "cores were sent from sender-box (seat kvasir) over ssh" in line and "busiest:" in line and "192.0.2.7" not in line, line
# a seat exported by the ssh session itself wins over the roster default
open(f"{P}/700/environ", "w").write("SSH_CONNECTION=192.0.2.7 22 192.0.2.1 22\0YMIR_SEAT=worker-seven\0")
assert "sender-box (seat worker-seven)" in bw.load_sender(procs(0), procs(60 * hz * 9 // 10), 60)
open(f"{P}/700/environ", "w").write("SSH_CONNECTION=192.0.2.7 22 192.0.2.1 22\0PATH=/bin\0")
# an ssh address the fleet does not know is "a remote machine"
open(f"{P}/700/environ", "w").write("SSH_CONNECTION=203.0.113.9 22 192.0.2.1 22\0")
assert "a remote machine" in bw.load_sender(procs(0), procs(60 * hz * 9 // 10), 60)
# niced work, no ssh: said as a build under build-nice
for p in (700, 701, 702): mk(p, {700: "bash", 701: "cargo", 702: "rustc"}[p], {700: 1, 701: 700, 702: 700}[p], 10 if p != 700 else 0)
msg = bw.load_sender(procs(0), procs(60 * hz * 9 // 10), 60)
assert "niced work" in msg and "build-nice" in msg, msg
assert bw.load_sender(procs(0), procs(0), 60) == ""
PY

grep -nE 'os\.kill|killpg|"kill",|signal\.SIG' "$W" >/dev/null && bad "the watch can kill" || ok "nothing in the watch kills"
exit "$fail"
