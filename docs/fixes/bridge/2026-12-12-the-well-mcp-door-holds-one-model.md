# The well's MCP door holds one embedding model

**Date:** 2026-12-12 · **Component:** bridge · **Found by:** plan 409 §5 (the lean house): well-mcp peaked at 488 MB on
the heart and held 386 MB in swap

## What broke

`well-mcp` (`:8317/mcp`) ran the engram engine's own `engram-mcp` under mcp-proxy. Its pool keeps one `Engram` per
agent scope, and the engine builds an embedding model per `Engram`, so every agent that used the door loaded its own
copy: about 126 MB and a thread pool of one thread per core each. Measured on a scratch copy of the well with four
agent scopes: **673 MB and 111 threads**. The bridge on the same seat held one more copy of the same model.

## The fix

- `bin/bridge/well-mcp-serve.py` runs the same server (the engine's `engram.mcp_server.main`, the same tools and
  arguments) after `bin/bridge/well_model.py` has made every scope share one model with capped threads, let go after
  `MIMIR_EMBED_IDLE_S` seconds unused (the bridge's module, from the bridge's PR).
- `bin/bridge/well-mcp-serve.sh` runs it on the engine's interpreter (`mimir-bridge.sh --python`, the one resolver).
  Where the engine does not import there, it runs the plain `engram-mcp` with the same arguments, so the door is never
  lost.
- `tools/mill/systemd/well-mcp.service` runs `__YMIR_BIN_DIR__/bridge/well-mcp-serve.sh`, and the fleet step renders
  it like its templated siblings (mcp-gateway, mimir), so the unit names the pin.
- `well-mcp` joins `config/units.yaml` as an adopted unit with its budget: `{ memory_mb: 320, idle_cpu_pct: 1 }`.

| Four agent scopes | Before | After |
|---|---|---|
| Memory | 673 MB | 287 MB |
| Threads | 111 | 10 |

## Test

`bin/bridge/tests/test_well_mcp_lean.sh` (gate `well-mcp-lean`): the unit and the fleet step; one model load for four
scopes through the wrapper (a stand-in engine); the fallback to the plain door; and, where the engine is installed,
the real door held to its budget and answering a recall exactly as the plain door does.

## After merge

The heart's unit is re-rendered by the fleet step (`bin/fleet/fleet-ensure.sh`), then the helm restarts
`well-mcp.service`. This errand restarted nothing. The numbers: `docs/performance/well-mcp.md`.
