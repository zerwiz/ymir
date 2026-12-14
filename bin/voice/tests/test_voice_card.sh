#!/usr/bin/env bash
# test_voice_card.sh — the voice never takes room the model rail needs (plan 423).
#
# WHY (measured 2026-12-13): the rail's biggest preset takes 14,970 of 16,384 MiB alone and fails with
# "cudaMalloc failed" beside a running voice engine. So the two cannot both be on the card, and the rail wins:
#   1. the engine does not start while the card is short, or while the rail is loading;
#   2. an idle engine lets go the moment the rail starts loading;
#   3. a held call moves on only when the loading model cannot fit beside it;
#   4. a machine with no card is never refused.
#
# A fake nvidia-smi and a fake rail stand in, so no card and no model is touched.
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
CARD="$HERE/../voice-card.py"
T=$(mktemp -d)
trap '[ -n "${RAIL_PID:-}" ] && kill "$RAIL_PID" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
is()  { local want="$1" label="$2"; shift 2; local out rc; out=$("$@" 2>&1); rc=$?
        [ "$rc" = "$want" ] && ok "$label" || bad "$label" "rc=$rc: $out"; }

mkdir -p "$T/bin" "$T/home/.pi/agent"
cat > "$T/bin/nvidia-smi" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *memory.free*)    cat "$FREE" ;;
  *memory.total*)   echo 16384 ;;
  *compute-apps*)   echo "/usr/bin/voxtype, 480" ;;
esac
SH
chmod +x "$T/bin/nvidia-smi"
export PATH="$T/bin:$PATH" HOME="$T/home" FREE="$T/free"
# two "models": 12 GiB and 2 GiB of weights, as sparse files
truncate -s 12G "$T/big-00001-of-00002.gguf"; truncate -s 1G "$T/big-00002-of-00002.gguf"; truncate -s 2G "$T/small.gguf"

python3 - "$T/port" "$T/models.json" <<'PY' &
import os, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
portfile, body = sys.argv[1], sys.argv[2]
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        want = body + ".key"
        if os.path.exists(want) and self.headers.get("Authorization") != "Bearer " + open(want).read():
            self.send_response(401); self.end_headers(); return
        data = open(body, "rb").read()
        self.send_response(200); self.end_headers(); self.wfile.write(data)
    def log_message(self, *a):
        pass
srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
open(portfile, "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
RAIL_PID=$!
for _ in $(seq 1 50); do [ -s "$T/port" ] && break; sleep 0.1; done
export XDG_CONFIG_HOME="$T/home/.config"
unset YMIR_VOICE_HEAD_KEY_PROVIDER
export YMIR_VOICE_RAIL_URL="http://127.0.0.1:$(cat "$T/port")"
unset YMIR_VOICE_VRAM_MIB YMIR_VOICE_PIPELINES
rail() { printf '{"data":[{"id":"%s","status":{"value":"%s","args":["x","--model","%s"]}}]}' "$1" "$2" "$3" > "$T/models.json"; }

rail none unloaded "$T/small.gguf"
echo 15000 > "$FREE"; is 0 "an empty card: the voice may start" python3 "$CARD" fits
echo 1500  > "$FREE"; is 1 "a short card: it stays down" python3 "$CARD" fits
echo 2500  > "$FREE"; is 0 "one pipeline fits in 2.5 GiB" python3 "$CARD" fits
YMIR_VOICE_PIPELINES=2 is 1 "two pipelines do not" python3 "$CARD" fits
is 1 "nothing loading: nothing to yield to" python3 "$CARD" yield

rail big loading "$T/big-00001-of-00002.gguf"
echo 15000 > "$FREE"; is 1 "the rail is loading: the voice does not start" python3 "$CARD" fits
is 0 "an idle engine gives way to any load" python3 "$CARD" yield
is 0 "a held call moves on for a model that needs the card (both shards counted)" python3 "$CARD" yield --held

rail small loading "$T/small.gguf"
is 1 "a held call stays beside a model that fits" python3 "$CARD" yield --held

# no provider is built in: a keyed rail keeps the engine down until this machine names one
rail small unloaded "$T/small.gguf"
printf 'k1' > "$T/models.json.key"
printf '{"myrail":{"key":"k1"},"llama-swap":{"key":"k1"}}' > "$HOME/.pi/agent/auth.json"
out=$(python3 "$CARD" fits); rc=$?
[ "$rc" = 1 ] && [[ "$out" == *"YMIR_VOICE_HEAD_KEY_PROVIDER is unset"* ]] && ok "no provider named: refused, and says unset" || bad "no provider named: refused, and says unset" "rc=$rc: $out"
YMIR_VOICE_HEAD_KEY_PROVIDER=myrail is 0 "the provider from the environment opens the rail" python3 "$CARD" fits
mkdir -p "$XDG_CONFIG_HOME/ymir"; echo 'YMIR_VOICE_HEAD_KEY_PROVIDER=myrail' > "$XDG_CONFIG_HOME/ymir/voice.env"
is 0 "the provider from voice.env opens the rail" python3 "$CARD" fits
rm "$XDG_CONFIG_HOME/ymir/voice.env" "$T/models.json.key"

# the watcher beside the engine acts on it: a fake systemctl shows the unit killed and stopped
cat > "$T/bin/systemctl" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
# the real unit takes the watcher down with it: the reason must already be written by now
case "$*" in *SIGKILL*) grep -q 'yield:' "$YMIR_HOME/state/voice/idle.log" 2>/dev/null && echo why-first >> "$CALLS" ;; esac
SH
chmod +x "$T/bin/systemctl"; export CALLS="$T/calls"; : > "$CALLS"
rail big loading "$T/big-00001-of-00002.gguf"
mkdir -p "$T/yh"
YMIR_HOME="$T/yh" YMIR_VOICE_ON_CARD=1 YMIR_VOICE_PORT=9 timeout 30 bash "$HERE/../voice-idle.sh" watch >/dev/null 2>&1
grep -q 'kill --signal=SIGKILL ymir-voice-host.service' "$CALLS" && ok "the watcher takes the engine off the card at once" || bad "the watcher takes the engine off the card at once" "$(cat "$CALLS")"
grep -q 'why-first' "$CALLS" && ok "and writes why before the kill" || bad "and writes why before the kill" "$(cat "$CALLS")"

printf '#!/usr/bin/env bash\nexit 9\n' > "$T/bin/nvidia-smi"
is 0 "no card to read: never refused" python3 "$CARD" fits

printf 'voice card: %s ok / %s fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
