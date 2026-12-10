#!/usr/bin/env bash
# ymir-well-observe-timeout.test.sh — a slow write that LANDED is reported written, not timed out.
#
# Plan 405, fault F10 (2026-12-10). A cold bridge fetched its embedding model for 2m18s on the first
# observe; `well_observe` aborted at its timeout and told the model "the lesson was NOT written" while
# the episode count rose. The tool now reads the count before the write, and on a timeout reads it
# again: a count that rose is "written (the well answered slowly)", a count that did not is still a
# failure, and a well that cannot be counted says it does not know.
#
# Hermetic: a fake pi drives the real factory; the bridge is a real listener on 127.0.0.1.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EXT="$ROOT/.pi/extensions/ymir-well.ts"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }

RUN=""
if command -v bun >/dev/null 2>&1; then RUN="bun"
elif command -v node >/dev/null 2>&1 && node --experimental-strip-types -e '' >/dev/null 2>&1; then RUN="node --experimental-strip-types"
fi
[ -n "$RUN" ] || { printf '1..0 # skip no TypeScript-capable runtime (bun, or node with type stripping)\n'; exit 0; }

TMP="$(mktemp -d)"
# run_case runs inside $(...), so each bridge's pid is kept in a file the EXIT trap reads.
trap 'for p in $(cat "$TMP/pids" 2>/dev/null); do kill "$p" 2>/dev/null; done; rm -rf "$TMP"' EXIT

# A sealed worktree sparse-excludes `.pi/extensions/` (plan 405 F5), so the file this test proves is
# absent exactly where workers and reviewers run, and a skip there would hide F10 answered nowhere.
# When it is absent, the copy under test comes from the tree's own HEAD; skip only outside a tree.
if [ ! -f "$EXT" ]; then
  if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 && git -C "$ROOT" cat-file -e 'HEAD:.pi/extensions/ymir-well.ts' 2>/dev/null; then
    git -C "$ROOT" show 'HEAD:.pi/extensions/ymir-well.ts' >"$TMP/ymir-well.ts"
    EXT="$TMP/ymir-well.ts"
  else
    printf '1..0 # skip %s is not checked out and HEAD carries no copy\n' "$ROOT/.pi/extensions/ymir-well.ts"
    exit 0
  fi
fi
free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()'; }

# The bridge: /health counts episodes; /observe counts at once (mode=lands) or never (mode=lost),
# then answers only after a delay longer than the client's timeout.
cat >"$TMP/bridge.mjs" <<'EOF'
import http from "node:http";
const [port, mode] = [Number(process.argv[2]), process.argv[3]];
let episodes = 10;
http.createServer((req, res) => {
  if (req.url.startsWith("/health")) { res.writeHead(200, { "content-type": "application/json" }); return res.end(JSON.stringify({ status: "ok", episodes })); }
  if (req.url.startsWith("/observe")) {
    if (mode === "lands") episodes += 1;
    if (mode === "fast") { res.writeHead(200, { "content-type": "application/json" }); return res.end(JSON.stringify({ id: "e-fast", stored: true, store: "episodic", tags: ["run"] })); }
    return setTimeout(() => { try { res.writeHead(200); res.end("{}"); } catch {} }, 3000);
  }
  res.writeHead(404); res.end();
}).listen(port, "127.0.0.1");
EOF

cat >"$TMP/harness.mjs" <<'EOF'
const ext = await import(process.argv[2]);
const tools = [];
ext.default({ registerTool: (d) => tools.push(d), on: () => {}, registerMessageRenderer: () => {} });
const t = tools.find((x) => x.name === "well_observe");
const r = await t.execute("id", { content: "a lesson that changes behaviour", shape: "behaviour" });
console.log(JSON.stringify({ isError: !!r.isError, text: r.content.map((c) => c.text).join("\n") }));
EOF

run_case() {  # <mode> -> the tool's answer as JSON (one bridge, on its own port, per case)
  local PORT; PORT="$(free_port)"
  node "$TMP/bridge.mjs" "$PORT" "$1" >/dev/null 2>&1 & echo $! >> "$TMP/pids"
  for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s -m 1 "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break; sleep 0.2; done
  ( cd "$TMP" && YMIR_MEMORY_URL="http://127.0.0.1:$PORT" YMIR_WELL_TIMEOUT_MS=400 timeout 30 $RUN "$TMP/harness.mjs" "$EXT" 2>"$TMP/err" )
}
field() { python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d[sys.argv[2]])' "$1" "$2" 2>/dev/null; }

out="$(run_case lands)"
[ "$(field "$out" isError)" = False ] && ok "a slow write that landed is not an error" || bad "lands: $out $(head -3 "$TMP/err")"
case "$(field "$out" text)" in *"written to the well"*slow*) ok "it says written, and that the well answered slowly" ;; *) bad "lands text: $out" ;; esac

out="$(run_case lost)"
[ "$(field "$out" isError)" = True ] && ok "a timeout with no new episode is still an error" || bad "lost: $out"
case "$(field "$out" text)" in *"NOT written"*) ok "it says NOT written when the count did not rise" ;; *) bad "lost text: $out" ;; esac

out="$(run_case fast)"
case "$(field "$out" text)" in "written to the well: e-fast"*) ok "a prompt write still answers as before" ;; *) bad "fast: $out" ;; esac

[ "$fail" = 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
