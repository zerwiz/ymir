#!/usr/bin/env bash
# mcp-seat-quiet-ui — plan 324 F11: every seated MCP server carries `openUi: false`, so no UI window opens per call;
# an operator's explicit `openUi: true` is kept. Fenced: HOME and the pin are a temporary directory.
gate mcp-seat-quiet-ui "the MCP seat writes openUi false on every server and keeps an explicit true" bash "$ROOT/bin/gates/tests/test_mcp_seat_quiet_ui.sh"
