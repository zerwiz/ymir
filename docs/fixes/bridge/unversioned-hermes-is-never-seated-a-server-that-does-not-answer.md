## bridge · unversioned · 2026-12-25 — Hermes is never seated a server that does not answer

### Why
The judge's review of PR #1309, item 1. Plan 459 fix 4 left a dead loopback MCP server out of every harness but pi, except Hermes. `mcp-config-seat.py` called `seat_hermes(check)` without the dead set, and the Hermes seat (`src/ymir_runtime/hermes/seat.py`) seated every packet missing from Hermes with no probe. The judge ran `plan()` with a dead Firecrawl and it was seated.

The Hermes seat now probes the packet list by the same rule (`dead_doors`: a stdio server whose env names a loopback `_URL` that refuses one TCP connect; Ymir's own doors are never probed; `YMIR_MCP_HEALTH=off` turns it off). A dead server is named `held` and never seated. An entry Ymir owns is disabled, never deleted. Its ledger row is marked `held`, and the seat enables it again once it answers. `--check` names that write `would-disable`. The operator's own entry is left alone. The doctor plans with the same dead set. The bridge's own Hermes half now does the same for an entry the side ledger records as Ymir's: it disables it and marks it `held`.

### Files
- `bin/bridge/mcp-config-seat.py`
- `src/ymir_runtime/hermes/seat.py`
- `src/ymir_runtime/hermes/doctor.py`
- `bin/bridge/tests/test_mcp_dead_doors.sh`
