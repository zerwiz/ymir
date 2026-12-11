#!/usr/bin/env bash
# The well bridge outlives the session that raised it, and its log outlives a restart (plan 405, F9).
#
# Measured 2026-12-10 on a seat whose roles own no `mimir` unit: `--start` ran the bridge with nohup
# inside the caller's own cgroup (a desktop shell's service), so the bridge died with that session,
# and the next `--start` truncated the log, erasing the only evidence of why. Now:
#   1. with a user systemd and no installed mimir.service, `--start` raises the bridge as its OWN
#      transient user unit (systemd-run --user, Restart=on-failure), out of the caller's cgroup;
#   2. the log is APPENDED, each start stamped, so a death is still readable after the revival;
#   3. with no systemd-run (or YMIR_BRIDGE_SYSTEMD_RUN=none) the nohup road stands, appending too.
# Hermetic: stub systemd-run/systemctl on PATH, a stand-in interpreter that serves the port.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"
cleanup() { for p in $(cat "$t/pids" 2>/dev/null); do kill "$p" 2>/dev/null; done; rm -rf "$t"; }
trap cleanup EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }
free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }

mkdir -p "$t/bin" "$t/home/state" "$t/home/hodd/memory"
# the stand-in engine interpreter: `-c "import engram"` passes, a run serves the bridge port
cat > "$t/py" <<EOF
#!/usr/bin/env bash
[ "\${1:-}" = -c ] && exit 0
echo "\$\$" >> "$t/pids"
exec python3 -m http.server --bind 127.0.0.1 "\$MIMIRSBRUNN_PORT"
EOF
chmod +x "$t/py"
# systemd-run: record the argv, then run the command detached with the --setenv values
cat > "$t/bin/systemd-run" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$t/systemd-run.calls"
envs=(); cmd=()
for a in "\$@"; do
  case "\$a" in --setenv=*) envs+=("\${a#--setenv=}") ;; --*|-p) ;; *=*) ;; *) cmd+=("\$a") ;; esac
done
env "\${envs[@]}" setsid "\${cmd[@]}" >/dev/null 2>&1 < /dev/null &
echo \$! > "$t/unit.pid"; echo \$! >> "$t/pids"
EOF
cat > "$t/bin/systemctl" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *"cat mimir.service"*) exit 1 ;;
  *"show -p MainPID --value"*) cat "$t/unit.pid" 2>/dev/null ;;
esac
exit 0
EOF
chmod +x "$t/bin/systemd-run" "$t/bin/systemctl"

common_env=(YMIR_HOME="$t/home" YMIR_STATE_DIR="$t/home/state" ENGRAM_DB="$t/home/hodd/memory/kaia.engram"
            YMIR_ENGRAM_PYTHON="$t/py")
LOG="$t/home/state/mimir-bridge.log"

# ── 1. a user systemd: the bridge is its own unit, and the old log survives ─────
printf 'an older run died here: the evidence\n' > "$LOG"
port="$(free_port)"
out="$(env "${common_env[@]}" MIMIRSBRUNN_PORT="$port" PATH="$t/bin:$PATH" bash "$root/bin/bridge/mimir-bridge.sh" --start 2>&1)"
printf '%s' "$out" | grep -q started && ok "the bridge started" || bad "start: $out"
grep -q -- '--user' "$t/systemd-run.calls" 2>/dev/null && grep -q -- '--unit=ymir-mimir-bridge' "$t/systemd-run.calls" \
  && ok "it was raised as its own transient user unit (out of the caller's cgroup)" \
  || bad "systemd-run was not asked: $(cat "$t/systemd-run.calls" 2>/dev/null)"
grep -q -- 'Restart=on-failure' "$t/systemd-run.calls" 2>/dev/null && ok "the unit restarts the bridge on a failure" || bad "no Restart=on-failure"
grep -q 'an older run died here' "$LOG" && ok "the previous run's log survived the start" || bad "the log was truncated"
grep -q '^==== mimir-bridge start ' "$LOG" && ok "the start is stamped in the log" || bad "no start stamp: $(cat "$LOG")"

# ── 2. no systemd-run: the nohup road, appending ───────────────────────────────
: > "$t/systemd-run.calls"
printf 'a second older line\n' >> "$LOG"
port="$(free_port)"
out="$(env "${common_env[@]}" MIMIRSBRUNN_PORT="$port" YMIR_BRIDGE_SYSTEMD_RUN=none PATH="$t/bin:$PATH" bash "$root/bin/bridge/mimir-bridge.sh" --start 2>&1)"
printf '%s' "$out" | grep -q started && ok "with no systemd-run the bridge still starts (nohup)" || bad "nohup start: $out"
[ ! -s "$t/systemd-run.calls" ] && ok "YMIR_BRIDGE_SYSTEMD_RUN=none keeps systemd-run out of it" || bad "systemd-run was asked anyway"
grep -q 'a second older line' "$LOG" && ok "the nohup road appends too" || bad "the nohup road truncated the log"

# ── 3. a seat with a pin raises the PIN's bridge, whatever tree called (2026-12-11) ───
mkdir -p "$t/pin/bin/bridge"; : > "$t/pin/bin/bridge/mimir-bridge.py"
: > "$t/systemd-run.calls"
port="$(free_port)"
out="$(env "${common_env[@]}" MIMIRSBRUNN_PORT="$port" YMIR_RUNTIME_DIR="$t/pin" PATH="$t/bin:$PATH" bash "$root/bin/bridge/mimir-bridge.sh" --start 2>&1)"
grep -q -- "$t/pin/bin/bridge/mimir-bridge.py" "$t/systemd-run.calls" && ok "the unit runs the pin's bridge, never the calling tree's" \
  || bad "the unit does not run from the pin: $(cat "$t/systemd-run.calls") $out"

# ── 4. a unit's short PATH: a bare interpreter name is found in ~/.local/bin ────
mkdir -p "$t/fake-home/.local/bin"; cp "$t/py" "$t/fake-home/.local/bin/py-only-here"
got="$(env "${common_env[@]}" YMIR_ENGRAM_PYTHON=py-only-here HOME="$t/fake-home" bash "$root/bin/bridge/mimir-bridge.sh" --python)"
[ "$got" = "$t/fake-home/.local/bin/py-only-here" ] && ok "an interpreter outside PATH is resolved in ~/.local/bin" || bad "resolved: $got"

[ "$fail" = 0 ] && echo "PASS the bridge outlives its caller and keeps its log" || { echo "FAIL mimir-bridge detach"; exit 1; }
