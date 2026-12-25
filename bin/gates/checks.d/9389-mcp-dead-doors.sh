#!/usr/bin/env bash
# mcp-dead-doors — a seat never lists an MCP server that does not answer (plan 459, fix 4).
#
# MEASURED 2026-12-25: every seat listed the local Firecrawl while it was down, and 74 of 74 calls in 30 days
# answered ECONNREFUSED. The seat render probes a stdio server's loopback service address and leaves a dead one
# out of every harness but pi (pi's files are the source).
gate mcp-dead-doors "a dead loopback MCP server is held out of the seat; a live one, pi's source and the record doors stay" \
     bash "$ROOT/bin/bridge/tests/test_mcp_dead_doors.sh"
