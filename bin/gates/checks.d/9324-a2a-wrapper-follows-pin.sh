#!/usr/bin/env bash
# a2a-wrapper-follows-pin — the A2A bridge's MCP entry follows the pin, never a release that is reaped (2026-12-12).
gate a2a-wrapper-follows-pin "the A2A bridge's MCP entry is re-pointed at the pin, never left on a reaped release" \
     bash "$ROOT/bin/bridge/tests/test_a2a_wrapper_follows_pin.sh"
