#!/usr/bin/env bash
# The well's MCP door holds one embedding model for every agent scope, and falls back to the plain door (plan 409 §5).
#
# Measured 2026-12-12: `well-mcp` ran the engine's own `engram-mcp`, which builds an embedding model per agent scope.
# Four agents on a scratch copy of the well: 673 MB and 111 threads; it peaked at 488 MB on the heart. Through
# `well-mcp-serve.sh` (bin/bridge/well_model.py): 289 MB and 10 threads, the same tools, the same answers. This proves:
#   1. the unit template runs the pin's well-mcp-serve.sh, templated like its siblings, and the fleet step renders it;
#   2. through the wrapper, four agent scopes load the model once (a stand-in engine counts the loads);
#   3. where the engine does not import, the wrapper runs the plain engram-mcp, so the door is never lost;
#   4. live, where the engine is installed: four scopes hold inside the budget line in units.yaml, and a recall
#      answers exactly as the plain door does.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

# ── 1. the unit ────────────────────────────────────────────────────────────────
u="$root/tools/mill/systemd/well-mcp.service"
grep -q '^ExecStart=.*mcp-proxy .* -- /bin/bash __YMIR_BIN_DIR__/bridge/well-mcp-serve.sh --db ' "$u" \
  && ok "the unit runs the pin's well-mcp-serve.sh under mcp-proxy" || bad "the unit: $(grep ExecStart "$u")"
grep -qE '^ +[a-z|-]*\|well-mcp\)$' "$root/bin/fleet/fleet-ensure.sh" \
  && ok "the fleet step renders well-mcp as a templated unit" || bad "fleet-ensure does not render well-mcp's template"
grep -qE 'name: well-mcp, .*budget: \{ *memory_mb: *[0-9]+' "$root/.agents/config/units.yaml" \
  && ok "well-mcp declares its budget in units.yaml" || bad "well-mcp has no budget line in units.yaml"

# ── 2. one model for four scopes, through the wrapper ───────────────────────────
mkdir -p "$t/stub/engram" "$t/bin"
cat > "$t/stub/engram/core.py" <<'PY'
import threading
LOADS = []
DEFAULT_MODEL = "m"
class Embedder:
    def __init__(self, model_name=DEFAULT_MODEL, cache_size=8, threads=None):
        self._model = None; self._threads = threads; self._lock = threading.Lock()
    def embed(self, text):
        with self._lock:
            if self._model is None:
                LOADS.append(self._threads); self._model = object()
            return [0.0]
class Engram:
    def __init__(self, path=":memory:", embedder_model=DEFAULT_MODEL, agent_id=None, **kw):
        self._embedder = Embedder(embedder_model)
PY
cat > "$t/stub/engram/mcp_server.py" <<'PY'
import sys
from . import core
def main():
    pool = [core.Engram(path=sys.argv[sys.argv.index("--db") + 1], agent_id=a) for a in (None, "a", "b", "c")]
    for e in pool: e._embedder.embed("x")
    print(f"loads={len(core.LOADS)} threads={core.LOADS[0]} argv0={sys.argv[0]}")
    return 0
PY
printf 'from .core import Engram\n' > "$t/stub/engram/__init__.py"
printf '#!/usr/bin/env bash\nPYTHONPATH="%s/stub" exec python3 "$@"\n' "$t" > "$t/py"
chmod +x "$t/py"
out="$(YMIR_ENGRAM_PYTHON="$t/py" bash "$root/bin/bridge/well-mcp-serve.sh" --db "$t/w.engram" 2>&1)"
[ "$out" = "loads=1 threads=4 argv0=engram-mcp" ] && ok "four scopes load the model once, with 4 threads, as engram-mcp" \
  || bad "through the wrapper: $out"

# ── 3. no engine under the interpreter: the plain door runs ─────────────────────
# An interpreter that cannot import the engine, by construction: the system python3 can, on a seat where engram
# is installed in the user's site-packages (the heart), and then the wrapper rightly runs the real engine.
printf '#!/usr/bin/env bash\necho "plain engram-mcp $*"\n' > "$t/bin/engram-mcp"; chmod +x "$t/bin/engram-mcp"
printf '#!/usr/bin/env bash\nexit 1\n' > "$t/noengine"; chmod +x "$t/noengine"
out="$(YMIR_ENGRAM_PYTHON="$t/noengine" PATH="$t/bin:$PATH" bash "$root/bin/bridge/well-mcp-serve.sh" --db x.engram 2>/dev/null)"
[ "$out" = "plain engram-mcp --db x.engram" ] && ok "without the engine, the plain engram-mcp runs with the same arguments" \
  || bad "fallback: $out"

# ── 4. live: the real engine, held to its budget, answering as the plain door ────
py="$(bash "$root/bin/bridge/mimir-bridge.sh" --python 2>/dev/null)"
plain="$(command -v engram-mcp 2>/dev/null || echo "$HOME/.local/bin/engram-mcp")"
mem_mb="$(grep -E 'name: well-mcp,' "$root/.agents/config/units.yaml" | sed -nE 's/.*memory_mb: *([0-9]+).*/\1/p')"
if ! (cd "$t" && "$py" -c 'import engram.mcp_server, fastembed' >/dev/null 2>&1) || [ ! -x "$plain" ]; then
  printf 'ok - # SKIP the live budget: the engram engine is not installed here\n'
else
  cat > "$t/drive.py" <<'PY'
import json, subprocess, sys
p = subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
n = 0
def call(method, params=None, notify=False):
    global n
    msg = {"jsonrpc": "2.0", "method": method, **({"params": params} if params is not None else {})}
    if not notify:
        n += 1; msg["id"] = n
    p.stdin.write(json.dumps(msg) + "\n"); p.stdin.flush()
    while not notify:
        r = json.loads(p.stdout.readline() or "{}")
        if r.get("id") == n or not r: return r
call("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})
call("notifications/initialized", notify=True)
answer = None
for agent in (None, "kaia", "forseti", "huginn"):
    call("tools/call", {"name": "remember", "arguments": {"content": f"{agent} measured the well at 289 MB", **({"agent_id": agent} if agent else {})}})
    r = call("tools/call", {"name": "recall", "arguments": {"query": "the well measured", "k": 3, **({"agent_id": agent} if agent else {})}})
    answer = answer or r.get("result", {}).get("content")
rss = int([l for l in open(f"/proc/{p.pid}/status") if l.startswith("VmRSS")][0].split()[1]) // 1024
p.kill()
print(json.dumps({"rss": rss, "answer": answer}))
PY
  norm() { python3 -c 'import json,re,sys;d=json.load(sys.stdin);print(re.sub(r"[0-9a-f]{8}-[0-9a-f-]{27}|\d{4}-\d\d-\d\dT[\d:.+Z-]+","",json.dumps(d["answer"])))' 2>/dev/null; }
  w="$(cd "$t" && "$py" "$t/drive.py" /bin/bash "$root/bin/bridge/well-mcp-serve.sh" --db "$t/a.engram" | tail -1)"
  pl="$(cd "$t" && "$py" "$t/drive.py" "$plain" --db "$t/b.engram" | tail -1)"
  rss="$(printf '%s' "$w" | python3 -c 'import json,sys;print(json.load(sys.stdin)["rss"])' 2>/dev/null)"
  [ -n "$rss" ] && [ "$rss" -le "$mem_mb" ] && ok "four scopes hold ${rss} MB, inside the ${mem_mb} MB budget" \
    || bad "four scopes hold ${rss:-?} MB, budget ${mem_mb} MB ($w)"
  a="$(printf '%s' "$w" | norm)"; b="$(printf '%s' "$pl" | norm)"
  [ -n "$a" ] && [ "$a" = "$b" ] && ok "a recall answers as the plain door does" || bad "the answers differ: $a | $b"
fi
exit "$fail"
