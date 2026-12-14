#!/usr/bin/env bash
# test_voice_door_ear_model.sh — an ear checkpoint the machine lacks is fetched before the offline engine starts,
# and a card seat with no gate is said as that.
#
# Usage: test_voice_door_ear_model.sh
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
DOOR="$ROOT/bin/voice/voice-door.sh"

pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/venv/bin"
eval "$(awk '/^ensure_stt_model\(\) \{/,/^\}/' "$DOOR")"
say() { printf '%s\n' "$*"; }; err() { printf '%s\n' "$*"; }
VENV="$TMP/venv"; STT=faster-whisper; STT_MODEL=ear-x

# a fake python: CACHED=1 the local look succeeds; NET=1 the fetch succeeds. Every call is logged.
cat > "$VENV/bin/python" <<PY
#!/usr/bin/env bash
case "\$2" in *local_files_only*) echo look >> "$TMP/calls"; [ "\${CACHED:-0}" = 1 ] ;; *) echo fetch >> "$TMP/calls"; [ "\${NET:-0}" = 1 ] ;; esac
PY
chmod +x "$VENV/bin/python"
run() { : > "$TMP/calls"; CACHED=$1 NET=$2; export CACHED NET; out=$(ensure_stt_model); rc=$?; calls=$(tr '\n' ' ' < "$TMP/calls"); }

run 1 0; { [ $rc = 0 ] && [ "$calls" = "look " ]; } && ok "a cached ear is left alone" || bad "cached" "$rc $calls"
run 0 1; { [ $rc = 0 ] && [ "$calls" = "look fetch " ]; } && ok "a missing ear is fetched once" || bad "fetch" "$rc $calls"
run 0 0; case "$rc:$out" in 1:*"ear-x is not on this machine"*) ok "a fetch that fails stops the start and names the model" ;; *) bad "failed fetch" "$rc $out" ;; esac
STT_MODEL="$TMP"; run 0 0; { [ $rc = 0 ] && [ -z "$calls" ]; } && ok "a model folder is not looked up" || bad "folder" "$rc $calls"

awk '/^cmd_host\(\) \{/,/^\}/' "$DOOR" | grep -q 'ensure_stt_model || return 1' && ok "host asks before it raises the engine" || bad "host does not ask"

PY="${YMIR_VOICE_VENV:-$HOME/venvs/s2s}/bin/python"
"$PY" -c 'import websockets' 2>/dev/null || PY=python3
if "$PY" -c 'import websockets' 2>/dev/null; then
  why=$("$PY" - "$ROOT/bin/voice" <<'PYEOF'
import asyncio, importlib.util, sys
sys.path.insert(0, sys.argv[1])
spec = importlib.util.spec_from_file_location("gate", sys.argv[1] + "/voice-gate.py")
gate = importlib.util.module_from_spec(spec); spec.loader.exec_module(gate)
gate.http_json = lambda url, timeout: {"detail": "Not Found"}   # a bare engine where a gate was expected
print(asyncio.run(gate.Card(1).health())["why"])
PYEOF
)
  [ "$why" = "the card seat runs no voice gate" ] && ok "a card seat with no gate is said as that" || bad "no-gate reason" "$why"
else
  printf '  skip no websockets in this python: the gate reason is not exercised\n'
fi

grep -rq 'test_voice_door_ear_model.sh' "$ROOT/bin/gates/checks.d" && ok "the gate runs this test" || bad "not seated in bin/gates/checks.d"

printf '\n%s\n' "$([ "$fail" -eq 0 ] && echo "all $pass passed" || echo "$fail failed of $((pass + fail))")"
[ "$fail" -eq 0 ]
