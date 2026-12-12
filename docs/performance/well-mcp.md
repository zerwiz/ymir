# Performance: the well's MCP door (`well-mcp`, `:8317/mcp`)

Measured 2026-12-12 on this seat against a scratch copy of the well, and on the heart read-only.

| | Before | After |
|---|---|---|
| The heart, live | 24 MB resident, 66 MB swap, peak 488 MB (plan 409's baseline) | |
| One agent scope in use | 290 MB, 72 threads | 289 MB, 10 threads |
| Four agent scopes | 673 MB, 111 threads | 287 MB, 10 threads |
| At rest (10 min unused) | as in use | about 95 MB (the bridge's measure; same module) |

Budget: `{ memory_mb: 320, idle_cpu_pct: 1 }` in `config/units.yaml`. Test: `bin/bridge/tests/test_well_mcp_lean.sh`.

## CHANGE LOG

- **2026-12-12** — measured and written by the lean-house round (plan 409 §5).
