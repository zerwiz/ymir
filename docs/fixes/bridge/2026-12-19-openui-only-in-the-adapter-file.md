# bridge · 2026-12-19 — `openUi` belongs only in pi's adapter file, not Pi's own `mcp.json`

### Why

Pi 1.10.0's `pi-mcp-adapter` 7.0.1 reads both `~/.pi/agent/mcp-adapter.json` (its own file) and
`~/.pi/agent/mcp.json` (Pi's own). Its translator accepts only Pi's fields from `mcp.json`; `openUi`
has no equivalent there, so it ignores it and prints a startup warning for every server that carries
it:

```
~/.pi/agent/mcp.json: Ignored settings (details in /mcp-adapter): "bolthorn": openUi; "firecrawl": openUi; … "playwright": openUi.
```

The 2026-11-19 quiet-UI seat (`96ab750b3`) passed `quiet_ui` as the formatter for BOTH files, so
`openUi: false` landed in `mcp.json` too and every server produced a warning line at Pi startup. The
adapter's own `mcp-adapter.json` also carried the setting, so the quiet UI itself still worked; the
warning was the defect.

### What changed

`bin/bridge/mcp-config-seat.py`: `seat_pi` keeps `quiet_ui` for `mcp-adapter.json` and uses a new
`pi_native` formatter for `mcp.json` that removes `openUi`. A server the operator set `openUi: true`
on keeps it in `mcp-adapter.json` as before. The seat on install and update rewrites `mcp.json`
without the key, and the startup warning is gone.

`bin/gates/tests/test_mcp_seat_quiet_ui.sh` and gate `9321-mcp-seat-quiet-ui` now prove the adapter
file carries the setting (and keeps explicit `true`) while `mcp.json` carries no `openUi` on any
server.

### Proof

- `bash bin/gates/tests/test_mcp_seat_quiet_ui.sh` — `mcp-adapter.json`: quiet includes `board`,
  `tools`, `well`, `bolthorn`, `skuld`, `firecrawl`, `snotra`, `playwright`; `viewer` kept open;
  `mcp.json`: carries no `openUi` -> PASS.
- `python3 -m py_compile bin/bridge/mcp-config-seat.py` — clean.
- On heimdall, `~/.pi/agent/mcp.json` was cleared of `openUi` (backup
  `mcp.json.bak-20261219-openui`); `mcp-adapter.json` keeps it.

## CHANGE LOG

- **2026-12-19** — opened: after the 2026-12-18 pi restart showed the ignored-settings warning for
  every seated server.
