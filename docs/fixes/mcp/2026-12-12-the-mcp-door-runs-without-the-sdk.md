# Ymir's MCP door runs without the MCP SDK

**Date:** 2026-12-12 · **Component:** mcp · **Found by:** plan 409 §5 (the lean house), counting who holds the memory
on a dev seat

## What broke

Every agent session (Claude Code, pi, Hermes, Codex, OpenCode) starts its own `bin/mcp/ymir-mcp.py` over stdio. The
door imported the MCP SDK's FastMCP, and that import alone holds **62 MB**: 665 modules, the pydantic models for the
whole protocol, the HTTP client and the web server, none of which a stdio door uses. One door held 71 MB. On this dev
seat 24 sessions held **24 doors, 1.7 GB**; on the heart, 6 doors, 276 MB.

## The fix

- `bin/mcp/lean_mcp.py` (new) serves MCP over stdio with the standard library: initialize, ping, tools, prompts,
  resources and batches. It keeps the part of FastMCP's API the door uses (`FastMCP`, `@mcp.tool()`, `add_prompt`,
  `Prompt.from_function`, `add_resource`, `FunctionResource`, `run`), so the door changed only its import.
- A tool's schema comes from its signature; a string is coerced to the declared int, float or bool, as the SDK's lax
  validation does. A tool call runs on its own thread, so a long call never stops a ping. Anything a tool prints goes
  to stderr, never into the protocol.
- `YMIR_MCP_SDK=1` runs the SDK again, for a comparison or a fault.
- The door no longer needs the SDK installed at all.

| One door after the handshake | Before | After |
|---|---|---|
| Memory | 71 MB | 27 MB |
| 24 sessions on a dev seat | 1.7 GB | about 650 MB |

The 47 tools, 29 prompts and 68 resources are the same; every tool's arguments, types and defaults match the SDK's;
the same calls give the same text. The one difference: an unknown method answers `-32601` (method not found), the
JSON-RPC code, where the SDK said `-32602`.

## Test

`bin/mcp/tests/test_lean_mcp.py` (gate `lean-mcp`), against the real door: the handshake, the schemas, calls,
coercion, tool errors, an unknown tool and method, prompts, resources, a batch, a printing tool, a ping during a long
call, at most 40 MB, no SDK import; and, where the SDK is installed, the same tools and schemas as the SDK. The
existing `test_figures.py`, `test_pin_root.py`, `test_mcp_parity_guard.sh` and `--selftest` pass.

## After merge

Nothing to restart: every new session starts the pin's door. Sessions already running keep their old door until they
end. The numbers: `docs/performance/ymir-mcp.md`.
