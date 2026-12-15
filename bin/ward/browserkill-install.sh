#!/usr/bin/env bash
# browserkill-install.sh — seat the kill tracer and its GPU note (plan 152 / 271). Needs root: run it with sudo.
#
#   sudo bin/ward/browserkill-install.sh            install and (re)start
#   bin/ward/browserkill-install.sh --check         what is seated, and whether it matches the repo
#   bin/ward/browserkill-install.sh --self-test [probe]   load the probe with this kernel's field names
#
# Seats /etc/ymir/browserkill.bt (the probe), writes browserkill-trace.service (the tracer) and adds
# browserkill-note.service, which pipes the tracer's journal through browserkill-note.sh.
# The tracer is restarted daily and capped: bpftrace's symbol cache grows with every ustack() and is never freed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'browserkill-install.sh — seat the kill tracer and its GPU note (plan 152 / 271).'; exit 0 ;; esac; fi
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BT=/etc/ymir/browserkill.bt; UNIT=/etc/systemd/system/browserkill-note.service
TRACE_UNIT=/etc/systemd/system/browserkill-trace.service
# self_test <probe> — load the probe against this kernel (plan 444, P-0085): a kernel that renames
# a field makes `bpftrace` refuse the whole script, and that is found HERE, before it is seated,
# not in a unit that stays failed until someone reads its journal.
self_test() {
  local probe="$1" out rc
  command -v bpftrace >/dev/null 2>&1 || { printf 'bpftrace is not installed'; return 1; }
  if command -v timeout >/dev/null 2>&1; then
    out="$(timeout 30 bpftrace -q "$probe" -c /bin/true 2>&1)"; rc=$?
  else
    out="$(bpftrace -q "$probe" -c /bin/true 2>&1)"; rc=$?
  fi
  if [ "$rc" != 0 ] || printf '%s' "$out" | grep -qiE 'ERROR:|Struct/union|does not contain a field|syntax error|Cannot resolve'; then
    printf '%s' "$out" | tail -3
    return 1
  fi
  return 0
}
if [ "${1-}" = "--self-test" ]; then
  _p="${2:-$HERE/browserkill.bt}"
  if _msg="$(self_test "$_p")"; then
    echo "self-test: ok — $_p loads with this kernel's field names"
    exit 0
  fi
  echo "self-test: FAIL — $_p did not load: $_msg" >&2
  exit 1
fi
if [ "${1-}" = --check ]; then
  rc=0
  cmp -s "$HERE/browserkill.bt" "$BT" && echo "probe: current" || { echo "probe: STALE or absent — run: sudo $0"; rc=1; }
  if _cmsg="$(self_test "$BT")"; then echo "probe self-test: ok"
  else echo "probe self-test: FAILS — $_cmsg"; rc=1; fi
  grep -qs '^RuntimeMaxSec=' "$TRACE_UNIT" && echo "trace unit: current" || { echo "trace unit: STALE or absent — run: sudo $0"; rc=1; }
  [ -f "$UNIT" ] && echo "note unit: seated" || { echo "note unit: absent — run: sudo $0"; rc=1; }
  exit "$rc"
fi
[ "$(id -u)" = 0 ] || { echo "error: needs root — run: sudo $0" >&2; exit 1; }
command -v bpftrace >/dev/null 2>&1 || { echo "error: bpftrace is not installed" >&2; exit 1; }
# The probe must load on THIS kernel before a single installed file is touched.
if _st="$(self_test "$HERE/browserkill.bt")"; then
  echo "self-test: ok — the probe loads on this kernel"
else
  echo "error: browserkill probe self-test failed — nothing was installed: $_st" >&2
  exit 1
fi
install -d /etc/ymir
[ -f "$BT" ] && cp -p "$BT" "$BT.bak-$(date +%Y%m%d%H%M%S)"
install -m 0644 "$HERE/browserkill.bt" "$BT"
[ -f "$TRACE_UNIT" ] && cp -p "$TRACE_UNIT" "$TRACE_UNIT.bak-$(date +%Y%m%d%H%M%S)"
cat > "$TRACE_UNIT" <<U
[Unit]
Description=Name whoever signals a browser (plan 242) — tracepoint, not audit
After=systemd-modules-load.service
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
Type=simple
ExecStart=$(command -v bpftrace) -q $BT
Restart=always
RestartSec=5
RuntimeMaxSec=1d
MemoryMax=300M
Nice=-5

[Install]
WantedBy=multi-user.target
U
cat > "$UNIT" <<U
[Unit]
Description=Write the GPU's side of every browser kill (plan 271)
After=browserkill-trace.service
Requires=browserkill-trace.service
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
Type=simple
ExecStart=/bin/bash -c 'journalctl -fu browserkill-trace -n 0 -o cat | exec $HERE/browserkill-note.sh'
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
U
systemctl daemon-reload
systemctl enable browserkill-trace.service && systemctl restart browserkill-trace.service && systemctl enable --now browserkill-note.service
sleep 2
systemctl is-active browserkill-trace.service browserkill-note.service
journalctl -u browserkill-trace -n 5 --no-pager -o cat | grep -i -E "error|cannot|unknown" && echo "warning: the probe reported an error above (a kprobe name this kernel lacks?)"
echo "read the next death: journalctl -u browserkill-note -n 40"
