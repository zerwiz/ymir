## bridge · unversioned · 2026-12-25 — a seat never lists an MCP server that does not answer

### Why
Plan 459, fix 4. Every seat listed the local Firecrawl while it was down (P-0149), so agents tried it first, and 74 of 74 calls in 30 days answered ECONNREFUSED.

`mcp-config-seat.py` now probes, in its `seat` and `claude` actions, each stdio server whose env names a **loopback** service address (a key ending in `_URL`). The probe is one TCP connect. A server that refuses is named in a `health`/`held` row and taken out of every harness but pi: it is removed from Claude's user scope, and left out of opencode, cursor and the codex managed block. Pi's own files are the source, so they keep the operator's spec whole. The next `mcp-config.sh seat` after the server answers seats it again. Remote addresses and the gateway's record doors are never probed or dropped. `YMIR_MCP_HEALTH=off` turns the probe off. The `harness` print action is unchanged: it shows the whole set.

### Files
- `bin/bridge/mcp-config-seat.py`
- `bin/bridge/tests/test_mcp_dead_doors.sh`
- `bin/gates/checks.d/9389-mcp-dead-doors.sh`
