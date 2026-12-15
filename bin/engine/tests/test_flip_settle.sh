#!/usr/bin/env bash
# test_flip_settle.sh — a flip's exit list (plan 435 item 1): a process or unit that keeps running the
# release the flip replaced is either restarted from the new pin or named, and the flip is red.
#
# No real process or unit is touched: the process table is a file (YMIR_FLIP_SETTLE_TABLE), systemctl
# is a stand-in, and the Nornir loop is a test-owned `sleep`. The cases:
#   1. a registered service from the old release is restarted
#   2. a Nornir scheduler loop from the old release is stopped and the pin's door is started
#   3. a process outside the register is NAMED and the door exits 1
#   4. a desktop window on the old release is a clean skip (the design keeps it)
#   5. a clean table exits 0
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SETTLE="$ROOT/bin/engine/flip-settle.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"; [ -n "${loop:-}" ] && kill "$loop" 2>/dev/null' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }

export HOME="$T/home" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/state"
mkdir -p "$HOME" "$T/bin" "$T/releases/aaaaaa111111/bin/time" "$T/releases/bbbbbb222222/bin/time"
# the pin is a link to the new release, exactly as the flip leaves it
ln -sfn "$T/releases/bbbbbb222222" "$T/pin"
printf '#!/usr/bin/env bash\necho "$*" >>"$T/cron-starts"\n' >"$T/releases/bbbbbb222222/bin/time/nornir-cron-start.sh"
chmod +x "$T/releases/bbbbbb222222/bin/time/nornir-cron-start.sh"
cat >"$T/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$T/systemctl-calls"
exit "${FAKE_SYSTEMCTL_RC:-0}"
EOF
chmod +x "$T/bin/systemctl"
export PATH="$T/bin:$PATH"
export YMIR_RUNTIME_DIR="$T/pin" YMIR_RELEASES="$T" YMIR_FLIP_SETTLE_UNITS="svc.service"
export T

run() { env YMIR_FLIP_SETTLE_NO_RESCAN=1 bash "$SETTLE" "$@" 2>&1; }

# 1 + 2: a registered service and a scheduler loop on the old release are restarted
sleep 60 & loop=$!
{
  printf '111\x1fsvc.service\x1f%s\x1fbash %s/bin/x\x1f\x1f0::/user.slice/user@1000.service/app.slice/svc.service\n' "$T/releases/aaaaaa111111" "$T/releases/aaaaaa111111"
  printf '%s\x1f\x1fsleep\x1fbash %s/bin/time/nornir-cron-start.sh\x1f\x1f0::/user.slice/session-1.scope\n' "$loop" "$T/releases/aaaaaa111111"
  printf '333\x1felectron\x1f%s\x1f/usr/bin/electron --app=%s/apps/x\x1f\x1f0::/user.slice/app.slice/app-x.scope\n' "$T/releases/aaaaaa111111" "$T/releases/aaaaaa111111"
} >"$T/table"
: >"$T/systemctl-calls"; : >"$T/cron-starts"
out="$(YMIR_FLIP_SETTLE_TABLE="$T/table" run)"; rc=$?
[ "$rc" = 0 ] && ok "a registered service and a scheduler loop settle (exit 0)" || bad "settle rc=$rc out=$out"
grep -q 'restart svc.service' "$T/systemctl-calls" && ok "the registered service was restarted" || bad "systemctl was not called: $(cat "$T/systemctl-calls")"
for _ in $(seq 1 20); do grep -q 'nornir-cron-start.sh' "$T/cron-starts" 2>/dev/null && break; sleep 0.05; done
[ -s "$T/cron-starts" ] && ok "the pin's scheduler door was started" || bad "the scheduler was not started"
kill -0 "$loop" 2>/dev/null && bad "the old scheduler loop is still alive" || ok "the old scheduler loop was stopped"

# 3: a process outside the register is named and the door exits 1
printf '444\x1f\x1f%s\x1f%s/bin/other\x1f\x1f0::/user.slice/session-2.scope\n' "$T/releases/aaaaaa111111" "$T/releases/aaaaaa111111" >"$T/table"
out="$(YMIR_FLIP_SETTLE_TABLE="$T/table" run)"; rc=$?
[ "$rc" = 1 ] && ok "a leftover process makes the flip red (exit 1)" || bad "leftover rc=$rc out=$out"
printf '%s' "$out" | grep -q '"process"' && ok "the leftover is named" || bad "the leftover was not named: $out"

# 4: only a desktop window on the old release is a clean skip
printf '333\x1felectron\x1f%s\x1f/usr/bin/electron --app=%s/apps/x\x1f\x1f0::/user.slice/app.slice/app-x.scope\n' "$T/releases/aaaaaa111111" "$T/releases/aaaaaa111111" >"$T/table"
out="$(YMIR_FLIP_SETTLE_TABLE="$T/table" run)"; rc=$?
[ "$rc" = 0 ] && ok "an open desktop window is not a leftover" || bad "desktop window rc=$rc out=$out"

# 5: nothing stale
: >"$T/table"
out="$(YMIR_FLIP_SETTLE_TABLE="$T/table" run)"; rc=$?
[ "$rc" = 0 ] && ok "a clean table exits 0" || bad "clean rc=$rc out=$out"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
