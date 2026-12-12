#!/usr/bin/env bash
# lean-mcp — Ymir's MCP door serves its tools over stdio without the MCP SDK, inside its per-session budget (plan 409 §5, 2026-12-12).
gate lean-mcp "Ymir's MCP door answers the protocol with the standard library, holds at most 40 MB a session, and lists the same tools and schemas as the SDK" \
     python3 "$ROOT/bin/mcp/tests/test_lean_mcp.py"
