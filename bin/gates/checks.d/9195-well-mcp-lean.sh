#!/usr/bin/env bash
# well-mcp-lean — the well's MCP door holds one embedding model for every agent scope and falls back to the plain door (plan 409 §5, 2026-12-12).
gate well-mcp-lean "the well's MCP door runs the pin's well-mcp-serve.sh, loads one model for every agent scope, falls back to the plain engram-mcp, and holds to its budget" \
     bash "$ROOT/bin/bridge/tests/test_well_mcp_lean.sh"
