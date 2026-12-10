#!/usr/bin/env bash
# mcp-gateway-structured.test.sh — a tool with an output schema keeps its structured answer through the gateway.
#
# plan 405, fault F4 (2026-12-10). The well's tools (`recall`, `remember`, `stats`, …) declare an
# `outputSchema`, and the heart's well door answers each call with `structuredContent`. The gateway
# kept only `content`, so pi's MCP adapter refused every answer: "has an output schema but did not
# return structured content" — while the write itself had landed.
#
# The client below applies the rule the MCP SDK's client applies (and pi's adapter through it): a
# tool that declares an output schema must answer with `structuredContent`, an object that carries
# the schema's required properties, unless the answer is an error. When the SDK is installed on this
# machine (`MCP_SDK_DIR`, default ~/.fleet/node_modules), the real SDK client is asked as well.
#
# Three roads are proved: attached (passthrough), detached with a cached read, and detached with a
# queued write. No network double: the upstream is a real listener on 127.0.0.1.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GW="$ROOT/bin/bridge/mcp-gateway.sh"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }

command -v node >/dev/null 2>&1 || { printf '1..0 # skip node is absent\n'; exit 0; }

TMP="$(mktemp -d)"
GWPID=""; UPPID=""
cleanup() {
  [ -n "$UPPID" ] && kill "$UPPID" 2>/dev/null
  [ -n "$GWPID" ] && kill "$GWPID" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }
UP_PORT="$(free_port)"
GW_PORT="$(free_port)"
STATE="$TMP/state"; mkdir -p "$STATE/journal"

# ── the upstream: shaped like the well door (engram-mcp behind mcp-proxy) ────
cat >"$TMP/upstream.mjs" <<'EOF'
import http from "node:http";
const PORT = Number(process.argv[2]);
const TOOLS = [
  { name: "recall", description: "Recall", inputSchema: { type: "object" },
    outputSchema: { type: "object", properties: { result: { type: "array", items: { type: "object" } } }, required: ["result"] } },
  { name: "remember", description: "Remember", inputSchema: { type: "object" },
    outputSchema: { type: "object", additionalProperties: true } },
  { name: "stats", description: "Stats", inputSchema: { type: "object" },
    outputSchema: { type: "object", additionalProperties: true } },
];
const ANSWERS = {
  recall: { result: [{ id: "e1", content: "a lesson" }] },
  remember: { id: "e2", stored: true },
  stats: { counts: { episodic: 3 } },
};
http.createServer((req, res) => {
  let raw = "";
  req.on("data", (c) => (raw += c));
  req.on("end", () => {
    let m = {};
    try { m = JSON.parse(raw); } catch { m = {}; }
    const send = (o, extra = {}) => {
      const b = Buffer.from(JSON.stringify(o));
      res.writeHead(200, { "content-type": "application/json", "content-length": String(b.length), ...extra });
      res.end(b);
    };
    if (m.method === "initialize") return send({ jsonrpc: "2.0", id: m.id, result: { protocolVersion: "2025-06-18", capabilities: { tools: {} }, serverInfo: { name: "well", version: "1" } } }, { "mcp-session-id": "up1" });
    if (m.method === "notifications/initialized") { res.writeHead(202); return res.end(); }
    if (m.method === "tools/list") return send({ jsonrpc: "2.0", id: m.id, result: { tools: TOOLS } });
    if (m.method === "tools/call") {
      const s = ANSWERS[m.params.name] || {};
      return send({ jsonrpc: "2.0", id: m.id, result: { content: [{ type: "text", text: JSON.stringify(s) }], structuredContent: s, isError: false } });
    }
    return send({ jsonrpc: "2.0", id: m.id, error: { code: -32601, message: "no" } });
  });
}).listen(PORT, "127.0.0.1");
EOF

# ── the client: the SDK client's rule, applied to the gateway's answer ───────
cat >"$TMP/client.mjs" <<'EOF'
// node client.mjs <gateway-url> <tool> <args-json>  -> prints "ok" or the refusal pi would print
const [url, tool, argsJson] = process.argv.slice(2);
async function rpc(method, params, id) {
  const r = await fetch(url, { method: "POST", headers: { "content-type": "application/json", accept: "application/json, text/event-stream" },
    body: JSON.stringify({ jsonrpc: "2.0", id, method, params }) });
  const t = await r.text();
  const line = t.split("\n").filter((l) => l.startsWith("data:")).pop();
  return JSON.parse(line ? line.slice(5) : t);
}
const list = await rpc("tools/list", {}, 1);
const def = (list.result.tools || []).find((t) => t.name === tool);
const call = await rpc("tools/call", { name: tool, arguments: JSON.parse(argsJson || "{}") }, 2);
const res = call.result || {};
if (def && def.outputSchema && !res.isError) {
  if (!res.structuredContent) { console.log(`Tool ${tool} has an output schema but did not return structured content`); process.exit(1); }
  if (typeof res.structuredContent !== "object" || Array.isArray(res.structuredContent)) { console.log("structured content is not an object"); process.exit(1); }
  for (const k of def.outputSchema.required || []) {
    if (!(k in res.structuredContent)) { console.log(`structured content lacks the required '${k}'`); process.exit(1); }
  }
}
console.log("ok");
EOF

cat >"$TMP/sdk-client.mjs" <<'EOF'
// The real MCP SDK client, when this machine has one: node sdk-client.mjs <sdk-dir> <url> <tool> <args-json>
const [sdk, url, tool, argsJson] = process.argv.slice(2);
const { Client } = await import(`${sdk}/@modelcontextprotocol/sdk/dist/esm/client/index.js`);
const { StreamableHTTPClientTransport } = await import(`${sdk}/@modelcontextprotocol/sdk/dist/esm/client/streamableHttp.js`);
const c = new Client({ name: "pi-shaped", version: "1" });
await c.connect(new StreamableHTTPClientTransport(new URL(url)));
await c.listTools();
try { await c.callTool({ name: tool, arguments: JSON.parse(argsJson || "{}") }); console.log("ok"); }
catch (e) { console.log(String(e && e.message || e)); process.exit(1); }
finally { await c.close().catch(() => {}); }
EOF

start_upstream() { node "$TMP/upstream.mjs" "$UP_PORT" >"$TMP/up.log" 2>&1 & UPPID=$!; sleep 0.4; }
UPSTREAMS="{\"well\":{\"urls\":[\"http://127.0.0.1:$UP_PORT/mcp\"],\"local_first\":true}}"
WELL="http://127.0.0.1:$GW_PORT/mcp/well"

start_upstream
# BROKK_ROOT_OVERRIDE pins the gateway to THIS tree's server.mjs. Every seat shell exports it
# pointing at the primary checkout, so without it a worktree quietly tests main's gateway.
MCP_GATEWAY_STATE="$STATE" MCP_GATEWAY_PORT="$GW_PORT" MCP_GATEWAY_UPSTREAMS="$UPSTREAMS" \
  YMIR_HOST=gwbody BROKK_STATE_OVERRIDE="$STATE" BROKK_ROOT_OVERRIDE="$ROOT" \
  bash "$GW" serve >"$TMP/gw.log" 2>&1 &
GWPID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s -m 1 "http://127.0.0.1:$GW_PORT/health" >/dev/null 2>&1 && break; sleep 0.3; done

# ═══ 1. attached: the structured answer passes through ══════════════════════
for t in stats recall remember; do
  args='{}'; [ "$t" = recall ] && args='{"query":"lesson"}'; [ "$t" = remember ] && args='{"content":"x"}'
  out="$(node "$TMP/client.mjs" "$WELL" "$t" "$args" 2>&1)"
  [ "$out" = ok ] && ok "attached: $t keeps its structuredContent through the gateway" || bad "attached $t: $out"
done

SDK="${MCP_SDK_DIR:-$HOME/.fleet/node_modules}"
if [ -f "$SDK/@modelcontextprotocol/sdk/dist/esm/client/index.js" ]; then
  out="$(timeout 20 node "$TMP/sdk-client.mjs" "$SDK" "$WELL" stats '{}' 2>&1 | tail -1)"
  [ "$out" = ok ] && ok "the real MCP SDK client accepts the gateway's stats answer" || bad "SDK client: $out"
else
  ok "the real MCP SDK client is not installed here — the shaped client stands in # skip"
fi

# ═══ 2. detached: a cached read and a queued write still answer structured ══
kill "$UPPID" 2>/dev/null; wait "$UPPID" 2>/dev/null; UPPID=""
sleep 0.3
out="$(node "$TMP/client.mjs" "$WELL" recall '{"query":"lesson"}' 2>&1)"
[ "$out" = ok ] && ok "detached: a cached recall answers with structuredContent" || bad "detached recall: $out"
out="$(node "$TMP/client.mjs" "$WELL" remember '{"content":"offline lesson"}' 2>&1)"
[ "$out" = ok ] && ok "detached: a queued write answers with structuredContent" || bad "detached remember: $out"
[ -s "$STATE/journal/gwbody.jsonl" ] && ok "detached: the write still landed in the journal" || bad "journal empty"

[ "$fail" = 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
