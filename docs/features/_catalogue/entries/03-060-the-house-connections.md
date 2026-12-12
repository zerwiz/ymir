---
section: surfaces-what-you-look-at
---
| Portal | **The House gate — Connections** (Hlidskjalf `#/house/connections` · `GET /api/house/connections`) | Every MCP server the agents on this seat read (`~/.pi/agent/mcp.json`, `mcp-adapter.json`), described without a secret, with its state from pi-mcp-adapter's own `doctor` (connected · down · needs a sign-in · turned off), the record doors through this seat's gateway (`bin/bridge/mcp-gateway.sh status`), and a **Sign in** button: `bin/pi/mcp-signin.mjs` runs the adapter's own OAuth flow, the page opens the provider's page, and the adapter keeps the token | [Guide](docs/features/the-house-connections.md) |

## CHANGE LOG

- 2026-12-11 — Bilskirnir track C (plan 259 §15.9, item 4): the Connections room.
