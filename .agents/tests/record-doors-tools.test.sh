#!/usr/bin/env bash
# record-doors-tools.test.sh — the tools on each record door, listed and pinned.
#
# Measured 2026-12-12 (plan 405): the gateway lists one tool more than the heart on every door, and a
# harness showed 35 "tools" for the skills door that lists 1. Neither is a missing tool:
#   · `sync` is the GATEWAY's own verb (it pushes a seat's write journal to the heart). The heart has
#     no journal, so no door of its own may carry it.
#   · the skills door has one tool, `load_skill`, and one RESOURCE per skill; a harness that exposes
#     resources as tools counts them all.
# This test asks each door from this tree what it lists, and asks the gateway to add `sync` and
# nothing else. A verb added to or lost from a door has to be written here too.
#
# The ticket and meeting doors need @modelcontextprotocol/sdk (MCP_SDK_DIR, default
# ~/.fleet/node_modules); without it they are a stated skip. The memory door is the engine's own
# (engram-mcp), not this tree's, and is not listed here.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }

command -v node >/dev/null 2>&1 || { printf '1..0 # skip node is absent\n'; exit 0; }
command -v curl >/dev/null 2>&1 || { printf '1..0 # skip curl is absent\n'; exit 0; }

TMP="$(mktemp -d)"
PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
  rm -rf "$TMP"
}
trap cleanup EXIT

free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }

# The names in a tools/list answer (plain JSON or an event stream), sorted, on one line.
names() {
  python3 -c 'import json,sys
raw=sys.stdin.read()
for line in raw.splitlines():
    if line.startswith("data:"): raw=line[5:]; break
    if line.startswith("{"): raw=line; break
print(" ".join(sorted(t["name"] for t in json.loads(raw)["result"]["tools"])))' 2>/dev/null
}

rpc() { # <url> <body> [session-id]
  curl -s -m 10 -D "$TMP/head" -H 'content-type: application/json' \
    -H 'accept: application/json, text/event-stream' ${3:+-H "mcp-session-id: $3"} -d "$2" "$1"
}

list_http() { # <url> -> the sorted tool names
  local sid i
  for i in $(seq 1 50); do
    rpc "$1" '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' >/dev/null && break
    sleep 0.1
  done
  sid="$(sed -n 's/^[Mm]cp-[Ss]ession-[Ii]d: *//p' "$TMP/head" | tr -d '\r' | head -1)"
  rpc "$1" '{"jsonrpc":"2.0","method":"notifications/initialized"}' "$sid" >/dev/null
  rpc "$1" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' "$sid" | names
}

same() { # <label> <got> <want>
  local want; want="$(printf '%s\n' $3 | LC_ALL=C sort | tr '\n' ' ')"; want="${want% }"
  [ "$2" = "$want" ] && ok "$1" || bad "$1 — listed [$2], expected [$want]"
}

SKULD="blocks_clear blocks_status comments_list comments_post namespaces_create namespaces_list plans_create
 plans_get plans_list plans_pending plans_update sync_snapshot tickets_create tickets_get tickets_list tickets_update"
SNOTRA="snotra_list snotra_read snotra_search snotra_summary"
SKILLS="load_skill"

# ── the skills door (stdio, no dependencies) ────────────────────────────────
got="$(printf '%s\n' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  | SKILLS_DIR="$ROOT/.agents/skills" timeout 20 node "$ROOT/packages/mcp/skills/server.mjs" | names)"
same "the skills door lists load_skill alone" "$got" "$SKILLS"

# ── the ticket and meeting doors, as the heart runs them ────────────────────
SDK="${MCP_SDK_DIR:-$HOME/.fleet/node_modules}"
if [ ! -d "$SDK/@modelcontextprotocol/sdk" ]; then
  printf 'ok - # skip ticket and meeting doors: no @modelcontextprotocol/sdk under %s\n' "$SDK"
else
  mkdir -p "$TMP/doors/skuld" "$TMP/doors/snotra"
  cp "$ROOT/tools/tickets-mcp/server.mjs" "$ROOT/tools/tickets-mcp/ledger.mjs" "$TMP/doors/skuld/"
  cp "$ROOT/tools/snotra/server.mjs" "$TMP/doors/snotra/"
  ln -s "$SDK" "$TMP/doors/node_modules"
  SKULD_PORT="$(free_port)"; SNOTRA_PORT="$(free_port)"; GW_PORT="$(free_port)"
  env -u SKULD_BIND -u YMIR_FLEET_BIND PORT="$SKULD_PORT" YMIR_HOME="$TMP/home" \
    node "$TMP/doors/skuld/server.mjs" >"$TMP/skuld.log" 2>&1 & PIDS+=($!)
  env -u SNOTRA_BIND -u YMIR_FLEET_BIND PORT="$SNOTRA_PORT" SNOTRA_VAULT="$TMP/home" \
    node "$TMP/doors/snotra/server.mjs" >"$TMP/snotra.log" 2>&1 & PIDS+=($!)

  same "the ticket door lists its 16 verbs, no sync" "$(list_http "http://127.0.0.1:$SKULD_PORT/mcp")" "$SKULD"
  same "the meeting door lists its 4 verbs, no sync" "$(list_http "http://127.0.0.1:$SNOTRA_PORT/mcp")" "$SNOTRA"

  # ── through the gateway: the door's own verbs plus sync, nothing else ──────
  MCP_GATEWAY_PORT="$GW_PORT" MCP_GATEWAY_STATE="$TMP/state" MCP_GATEWAY_BIN="" MCP_GATEWAY_TOKEN_CMD="" \
  MCP_GATEWAY_UPSTREAMS="{\"skuld\":{\"urls\":[\"http://127.0.0.1:$SKULD_PORT/mcp\"]},\"snotra\":{\"urls\":[\"http://127.0.0.1:$SNOTRA_PORT/mcp\"]}}" \
    node "$ROOT/tools/mcp-gateway/server.mjs" >"$TMP/gateway.log" 2>&1 & PIDS+=($!)
  same "the gateway's ticket door is the ticket door plus sync" "$(list_http "http://127.0.0.1:$GW_PORT/mcp/skuld")" "$SKULD sync"
  same "the gateway's meeting door is the meeting door plus sync" "$(list_http "http://127.0.0.1:$GW_PORT/mcp/snotra")" "$SNOTRA sync"
fi

[ "$fail" = 0 ] && echo "ALL PASS"
exit "$fail"
