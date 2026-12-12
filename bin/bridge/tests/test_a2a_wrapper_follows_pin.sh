#!/usr/bin/env bash
# test_a2a_wrapper_follows_pin.sh — the A2A bridge's MCP entry follows the pin, never a release that is reaped (2026-12-12).
# Two seats started every harness with ENOENT on `…/releases/d0d5e2cca05c/bin/bridge/a2a-bridge-session.sh`: the seat
# re-pointed a RAW `a2abridge bridge` entry at the pin, but left one already on the wrapper as written — through a
# release path. Scratch pin; nothing real is read or written.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/pin/bin/mcp"; : >"$T/pin/bin/mcp/ymir-mcp.py"
YMIR_RUNTIME_DIR="$T/pin" python3 - "$ROOT" "$T/pin" <<'PY'
import importlib.util, sys
root, pin = sys.argv[1:3]
spec = importlib.util.spec_from_file_location("seat", root + "/bin/bridge/mcp-config-seat.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
want = pin + "/bin/bridge/a2a-bridge-session.sh"
fail = 0
def check(name, ok):
    global fail
    print(("ok   " if ok else "FAIL ") + name); fail |= (not ok)
env = {"A2A_DIRECTORY": "http://127.0.0.1:7777"}
reaped = {"command": "/x/.local/share/ymir/releases/d0d5e2cca05c/bin/bridge/a2a-bridge-session.sh", "args": [], "env": env}
out = m.a2a_on_session_wrapper(reaped)
check("a wrapper entry on a release path is re-pointed at the pin", out["command"] == want)
check("its env is kept", out.get("env") == env)
check("an entry already on the pin is left as it is", m.a2a_on_session_wrapper(out) == out)
raw = {"command": "/x/a2abridge", "args": ["bridge", "-bind", "1.2.3.4:8391"], "env": env}
check("a raw a2abridge entry still goes to the wrapper on the pin", m.a2a_on_session_wrapper(raw)["command"] == want)
other = {"command": "/x/something-else", "args": []}
check("another server's entry is untouched", m.a2a_on_session_wrapper(other) == other)
sys.exit(fail)
PY
