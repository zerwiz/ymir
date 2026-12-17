#!/usr/bin/env bash
# mcp-errand-close — the MCP close goes through eindri-acclaim.sh (proving the PR) then eindri-control.sh exit, never seats.sh.
gate mcp-errand-close "ymir_errand close files the outcome through eindri-acclaim.sh with a PR and stops the seat, never seats.sh" \
     python3 "$ROOT/bin/mcp/tests/test_errand_close.py"
