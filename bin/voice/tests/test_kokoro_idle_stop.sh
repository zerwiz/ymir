#!/usr/bin/env bash
# test_kokoro_idle_stop.sh — the idle-stop never lowers the speech server under a live Rödd session (2026-12-15).
#
# The claims:
#   1. an idle server (old stamp, no lease) is stopped once;
#   2. a fresh Rödd session lease keeps it up, however old the stamp;
#   3. a stale session lease no longer holds it;
#   4. Skírnir's lease still holds it, as before.
# A fake systemctl stands in, so nothing real is stopped.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
SCRIPT="$ROOT/tools/systemd/kokoro-idle-stop.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }
mkdir -p "$T/bin" "$T/run"
cat > "$T/bin/systemctl" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *"show"*) echo "Mon 2026-01-05 10:00:00 UTC" ;;
  *is-active*) exit 0 ;;
  *stop*) : > "$STOPPED" ;;
esac
exit 0
SH
chmod +x "$T/bin/systemctl"
export STOPPED="$T/stopped"
run() { rm -f "$STOPPED"; env -i HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" RUNTIME_DIR="$T/run" STOPPED="$STOPPED" \
        SKIRNIR_TTS_LEASE="$T/skirnir.lease" "$@" bash "$SCRIPT" 2>&1; }
touch -d '1 hour ago' "$T/run/kokoro-last-use"
printf 'kokoro idle-stop — a live session is not idle\n'
run >/dev/null;                                  [ -f "$STOPPED" ] && ok "an idle server is stopped" || bad "an idle server is stopped"
: > "$T/run/ymir-voice-session.lease"
run >/dev/null;                                  [ ! -f "$STOPPED" ] && ok "a fresh session lease keeps it up" || bad "a fresh session lease keeps it up"
touch -d '10 minutes ago' "$T/run/ymir-voice-session.lease"
run >/dev/null;                                  [ -f "$STOPPED" ] && ok "a stale session lease no longer holds it" || bad "a stale session lease no longer holds it"
: > "$T/skirnir.lease"
run >/dev/null;                                  [ ! -f "$STOPPED" ] && ok "Skírnir's lease still holds it" || bad "Skírnir's lease still holds it"
printf 'kokoro idle-stop: %s ok / %s fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
