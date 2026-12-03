#!/usr/bin/env bash
# test_kokoro_serve_start.sh — kokoro-serve's start refuses a taken port at once, and starts on a free one
# (2026-12-03). Fenced: a fake engine, a throwaway listener on a free loopback port, no real unit touched.
#
#   · a port held by another program: exit 75 within a second, the holder named, the engine never run
#   · a free port: the engine is exec'd with --model full --port <that port>
#   · the unit drop-in stops retrying on 75 and runs this script
#
# Exit: 0 every case held · 1 a case failed · 0 with a skip line when python3 or ss is absent.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
START="$ROOT/bin/voice/kokoro-serve-start.sh"
UNIT="$ROOT/tools/systemd/kokoro-serve.service.d/20-one-port.conf"
command -v python3 >/dev/null && command -v ss >/dev/null || { echo "skip: python3 or ss absent"; exit 0; }
TMP="$(mktemp -d "${TMPDIR:-/tmp}/kokoro-start.XXXXXX")"
holder=""
trap '[ -n "$holder" ] && kill "$holder" 2>/dev/null; rm -rf "$TMP"' EXIT

fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

printf '#!/bin/sh\necho "engine $*" >"%s/ran"\n' "$TMP" >"$TMP/kokoro"; chmod +x "$TMP/kokoro"
free_port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }

# a port held by another program
p="$(free_port)"
python3 -c 'import socket,sys,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("127.0.0.1",int(sys.argv[1]))); s.listen(); time.sleep(30)' "$p" &
holder=$!
for _ in $(seq 1 40); do ss -Hltn "sport = :$p" | grep -q . && break; sleep 0.05; done
KOKORO_SERVICE_URL="http://127.0.0.1:$p" KOKORO_BIN="$TMP/kokoro" timeout 1 bash "$START" 2>"$TMP/err"; rc=$?
[ "$rc" = 75 ] && ok "a taken port: exit 75 at once" || bad "a taken port gave exit $rc"
grep -q "port $p is already held by pid $holder" "$TMP/err" && ok "the holder is named" || bad "stderr: $(cat "$TMP/err")"
[ ! -e "$TMP/ran" ] && ok "the engine was never started" || bad "the engine ran on a taken port"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; holder=""

# a free port
p="$(free_port)"
KOKORO_SERVICE_URL="http://127.0.0.1:$p" KOKORO_BIN="$TMP/kokoro" timeout 1 bash "$START" 2>/dev/null; rc=$?
[ "$rc" = 0 ] && grep -qx "engine serve --model full --port $p" "$TMP/ran" 2>/dev/null \
  && ok "a free port: the engine starts on it" || bad "free port exit $rc, ran: $(cat "$TMP/ran" 2>/dev/null)"

# the unit drop-in
grep -q '^RestartPreventExitStatus=75$' "$UNIT" && ok "the unit stops retrying on 75" || bad "no RestartPreventExitStatus=75"
grep -q 'bin/voice/kokoro-serve-start.sh' "$UNIT" && ok "the unit runs the start script" || bad "the unit does not run it"

exit "$fail"
