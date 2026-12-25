#!/usr/bin/env bash
# test_mcp_dead_doors.sh — a seat never lists an MCP server that does not answer (plan 459, fix 4).
#
# Why (measured 2026-12-25): every Claude seat listed the local Firecrawl while it was down (P-0149), so agents
# tried it first and 74 of 74 calls in 30 days answered ECONNREFUSED.
#
# Proved here, in a throwaway HOME with a stub `claude` CLI (never this machine's config):
#   1 · a stdio server whose loopback address refuses a connect is named `held` and removed from Claude's user
#       scope (`claude mcp remove`), and never added again;
#   2 · `--check` names it as drift before anything is written;
#   3 · pi's own files are the source and keep the server's spec whole;
#   4 · the same server is seated as before when its address answers;
#   5 · YMIR_MCP_HEALTH=off seats it without a probe;
#   6 · the record doors on the gateway are never probed or dropped;
#   7 · Hermes: its seat (src/ymir_runtime/hermes/seat.py) never seats a dead server, disables one Ymir owns
#       (never deletes it), enables it again once it answers, and leaves the operator's entry alone; the
#       bridge's own Hermes half disables a dead entry the ledger records as Ymir's.
#
#   bash bin/bridge/tests/test_mcp_dead_doors.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/bridge/mcp-config-seat.py"
T="$(mktemp -d)"
LIVE_PID=""
cleanup() { [ -n "$LIVE_PID" ] && kill "$LIVE_PID" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n     %s\n' "$1" "${2-}"; }

# a free port nobody listens on, and one a throwaway listener answers on
free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }
DEAD_PORT="$(free_port)"
LIVE_PORT="$(free_port)"
python3 -c 'import socket,sys,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(8)
time.sleep(120)' "$LIVE_PORT" &
LIVE_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  python3 -c 'import socket,sys;socket.create_connection(("127.0.0.1",int(sys.argv[1])),0.3)' "$LIVE_PORT" 2>/dev/null && break
  sleep 0.2
done

H="$T/home"; PI="$H/.pi/agent"; mkdir -p "$PI" "$T/bin" "$T/ymirhome/config"
cat >"$T/bin/claude" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CLAUDE_LOG"
exit 0
SH
chmod +x "$T/bin/claude"

seed() {  # <firecrawl url>
  cat >"$PI/mcp-adapter.json" <<JSON
{"mcpServers": {"firecrawl": {"command": "npx", "args": ["-y", "firecrawl-mcp"], "env": {"FIRECRAWL_API_URL": "$1"}},
                "keepme": {"command": "adapter-only"}}}
JSON
  printf '{"mcpServers": {}}\n' >"$PI/mcp.json"
  cat >"$H/.claude.json" <<JSON
{"mcpServers": {"firecrawl": {"type": "stdio", "command": "npx", "args": ["-y", "firecrawl-mcp"], "env": {"FIRECRAWL_API_URL": "$1"}}}}
JSON
  : >"$T/claude.log"
}
run() {  # <action> [args…]
  HOME="$H" PATH="$T/bin:/usr/bin:/bin" YMIR_HOME="$T/ymirhome" CLAUDE_LOG="$T/claude.log" YMIR_FIRECRAWL_URL= \
    python3 "$DOOR" 1 "$PI/mcp-adapter.json" "$@" 2>&1
}

# ── 1 · a dead door is held and removed from Claude ──
seed "http://127.0.0.1:$DEAD_PORT"
out="$(run claude)"
case "$out" in *'"health","held","firecrawl left out'*) good "a dead Firecrawl is named held" ;; *) bad "a dead Firecrawl is named held" "$out" ;; esac
grep -q '^mcp remove --scope user firecrawl$' "$T/claude.log" && good "and removed from Claude's user scope" \
  || bad "and removed from Claude's user scope" "$(cat "$T/claude.log")"
grep -q '^mcp add-json --scope user firecrawl ' "$T/claude.log" && bad "and never added again" "$(cat "$T/claude.log")" \
  || good "and never added again"
grep -q '^mcp add-json --scope user keepme ' "$T/claude.log" && good "a server with no service address is seated, unprobed" \
  || bad "a server with no service address is seated, unprobed" "$(cat "$T/claude.log")"
grep -q 'add-json --scope user well ' "$T/claude.log" && good "the record doors are seated, never probed" \
  || bad "the record doors are seated, never probed" "$(cat "$T/claude.log")"

# ── 2 · --check names it before anything is written ──
seed "http://127.0.0.1:$DEAD_PORT"
out="$(run claude --check)"; rc=$?
{ [ "$rc" = 1 ] && case "$out" in *'"claude","stale"'*firecrawl*) true ;; *) false ;; esac; } \
  && good "--check names the dead door as drift" || bad "--check names the dead door as drift" "rc=$rc $out"
[ -s "$T/claude.log" ] && bad "--check writes nothing" "$(cat "$T/claude.log")" || good "--check writes nothing"

# ── 3 · pi's own files keep the spec (pi is the source) ──
seed "http://127.0.0.1:$DEAD_PORT"
# PATH holds only the stub claude and the system: no real opencode, codex or hermes is seated by this test.
HOME="$H" PATH="$T/bin:/usr/bin:/bin" YMIR_HOME="$T/ymirhome" CLAUDE_LOG="$T/claude.log" YMIR_FIRECRAWL_URL= \
  python3 "$DOOR" 1 "$PI/mcp-adapter.json" seat >/dev/null 2>&1
python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))["mcpServers"]; assert "firecrawl" in d, d' "$PI/mcp-adapter.json" 2>/dev/null \
  && good "pi's source file keeps the dead server's spec whole" || bad "pi's source file keeps the dead server's spec whole" "$(cat "$PI/mcp-adapter.json")"

# ── 4 · a live door is seated as before ──
seed "http://127.0.0.1:$LIVE_PORT"
printf '{"mcpServers": {}}\n' >"$H/.claude.json"
out="$(run claude)"
case "$out" in *'"health","held"'*) bad "a live Firecrawl is not held" "$out" ;; *) good "a live Firecrawl is not held" ;; esac
grep -q '^mcp add-json --scope user firecrawl ' "$T/claude.log" && good "and it is seated in Claude" \
  || bad "and it is seated in Claude" "$(cat "$T/claude.log")"

# ── 5 · the switch ──
seed "http://127.0.0.1:$DEAD_PORT"
printf '{"mcpServers": {}}\n' >"$H/.claude.json"
out="$(YMIR_MCP_HEALTH=off run claude)"
grep -q '^mcp add-json --scope user firecrawl ' "$T/claude.log" && good "YMIR_MCP_HEALTH=off seats it with no probe" \
  || bad "YMIR_MCP_HEALTH=off seats it with no probe" "$out"

# ── 7 · Hermes ──
hermes_plan() {  # <firecrawl url> <case> — prints one verdict line
  PYTHONPATH="$ROOT/src" python3 - "$1" "$2" <<'PY2' 2>&1
import sys
from pathlib import Path
from ymir_runtime.hermes import seat as S
url, case = sys.argv[1], sys.argv[2]
spec = {"command": "npx", "args": ["-y", "firecrawl-mcp"], "env": {"FIRECRAWL_API_URL": url}}
packets = {"firecrawl": spec, "well": {"url": "http://127.0.0.1:1/mcp/well"}}
down = S.dead_doors(packets, {})
entry = {**S.core(S.hermes_shape(spec)), "enabled": True}
config, ledger = {}, {}
if case in ("owned", "revive"):
    config = {"mcp_servers": {"firecrawl": dict(entry, enabled=(case == "owned"))}}
    ledger = {"mcp_servers": {"firecrawl": {"value": S.core(S.hermes_shape(spec)),
                                            **({"state": S.HELD} if case == "revive" else {})}}}
if case == "operator":
    config = {"mcp_servers": {"firecrawl": dict(entry)}}
p = S.plan(config, packets, ledger, Path(""), Path("/nonexistent"), down=down)
st = {n: s for n, s, _ in p.rows}
fc = p.config["mcp_servers"].get("firecrawl")
print(f"down={sorted(down)} state={st.get('firecrawl')} present={fc is not None} "
      f"enabled={None if fc is None else fc.get('enabled', True)} "
      f"ledger={(p.ledger['mcp_servers'].get('firecrawl') or {}).get('state')} pending={[r[0] for r in p.pending]}")
PY2
}
out="$(hermes_plan "http://127.0.0.1:$DEAD_PORT" fresh)"
case "$out" in "down=['firecrawl'] state=held present=False"*) good "hermes: a dead server is held, never seated" ;;
  *) bad "hermes: a dead server is held, never seated" "$out" ;; esac
case "$out" in *"pending=['well'"*) good "hermes: the well door is never probed, still seated" ;;
  *) bad "hermes: the well door is never probed, still seated" "$out" ;; esac
out="$(hermes_plan "http://127.0.0.1:$LIVE_PORT" fresh)"
case "$out" in "down=[] state=seated present=True enabled=True"*) good "hermes: a live server is seated as before" ;;
  *) bad "hermes: a live server is seated as before" "$out" ;; esac
out="$(hermes_plan "http://127.0.0.1:$DEAD_PORT" owned)"
case "$out" in *"state=disabled present=True enabled=False ledger=held"*"'firecrawl'"*) good "hermes: a dead entry Ymir owns is disabled, never deleted (and --check names it)" ;;
  *) bad "hermes: a dead entry Ymir owns is disabled, never deleted (and --check names it)" "$out" ;; esac
out="$(hermes_plan "http://127.0.0.1:$LIVE_PORT" revive)"
case "$out" in *"state=corrected present=True enabled=True ledger=None"*) good "hermes: a held entry is enabled again once it answers" ;;
  *) bad "hermes: a held entry is enabled again once it answers" "$out" ;; esac
out="$(hermes_plan "http://127.0.0.1:$DEAD_PORT" operator)"
case "$out" in *"state=operator-owned present=True enabled=True"*) good "hermes: the operator's own dead entry is left alone" ;;
  *) bad "hermes: the operator's own dead entry is left alone" "$out" ;; esac
# the switch is read from the env the seat is given
off="$(PYTHONPATH="$ROOT/src" python3 -c 'from ymir_runtime.hermes import seat as S
print(S.dead_doors({"f": {"command": "x", "env": {"F_URL": "http://127.0.0.1:1"}}}, {"YMIR_MCP_HEALTH": "off"}))')"
[ "$off" = "{}" ] && good "hermes: YMIR_MCP_HEALTH=off probes nothing" || bad "hermes: YMIR_MCP_HEALTH=off probes nothing" "$off"

# the bridge's own Hermes half: a dead entry the ledger records as Ymir's is disabled and marked held
seed "http://127.0.0.1:$DEAD_PORT"
HH="$H/.hermes"; mkdir -p "$HH"
cat >"$HH/config.yaml" <<YAML
mcp_servers:
  firecrawl:
    command: npx
    args: ["-y", "firecrawl-mcp"]
    env: {FIRECRAWL_API_URL: "http://127.0.0.1:$DEAD_PORT"}
    enabled: true
  mine:
    command: npx
    env: {MINE_URL: "http://127.0.0.1:$DEAD_PORT"}
    enabled: true
YAML
printf '{"mcp_servers": {"firecrawl": {"value": {}}}}\n' >"$HH/.ymir-owned.json"
out="$(HOME="$H" PATH="$T/bin:/usr/bin:/bin" YMIR_HOME="$T/ymirhome" CLAUDE_LOG="$T/claude.log" YMIR_FIRECRAWL_URL= \
  python3 "$DOOR" 1 "$PI/mcp-adapter.json" seat --check 2>&1)"
case "$out" in *'"hermes","stale","would disable dead: firecrawl"'*) good "bridge hermes: --check names the dead owned entry" ;;
  *) bad "bridge hermes: --check names the dead owned entry" "$out" ;; esac
HOME="$H" PATH="$T/bin:/usr/bin:/bin" YMIR_HOME="$T/ymirhome" CLAUDE_LOG="$T/claude.log" YMIR_FIRECRAWL_URL= \
  python3 "$DOOR" 1 "$PI/mcp-adapter.json" seat >/dev/null 2>&1
v="$(python3 -c 'import json,sys,yaml; d=yaml.safe_load(open(sys.argv[1]))["mcp_servers"]; l=json.load(open(sys.argv[2]))["mcp_servers"]
print(d["firecrawl"]["enabled"], d["mine"]["enabled"], l["firecrawl"].get("state"))' "$HH/config.yaml" "$HH/.ymir-owned.json" 2>&1)"
[ "$v" = "False True held" ] && good "bridge hermes: the owned dead entry is disabled and held; the operator's is left alone" \
  || bad "bridge hermes: the owned dead entry is disabled and held; the operator's is left alone" "$v"

printf 'mcp-dead-doors: %d passed, %d failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
