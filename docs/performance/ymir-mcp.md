# Performance: Ymir's MCP door (`bin/mcp/ymir-mcp.py`)

Not a service: one copy per agent session, over stdio. Measured 2026-12-12.

| | Before (MCP SDK) | After (`lean_mcp.py`) |
|---|---|---|
| One door after the handshake | 71 MB | 27 MB |
| This dev seat, 24 sessions | 24 doors, 1.7 GB | about 650 MB |
| The heart, 6 sessions | 276 MB | about 160 MB |
| Modules imported | 665 for the SDK alone | the standard library and the door's own |

Budget (CI, `bin/mcp/tests/test_lean_mcp.py`): at most 40 MB per door after the handshake (`YMIR_MCP_BUDGET_MB`).

Beside it on this seat, one per session too: Smíðja's `smidja-mcp` (24 copies, 616 MB), measured in Smíðja's own round.

## CHANGE LOG

- **2026-12-12** — measured and written by the lean-house round (plan 409 §5).
