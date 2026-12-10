# The gateway keeps a tool's structured answer

**Date:** 2026-12-10 · **Component:** mcp (plan 405, F4)

## What was wrong

The well's tools declare an `outputSchema`, and the heart's well door answers each call with `structuredContent`.
The gateway (`tools/mcp-gateway/server.mjs`) kept only `content`. pi's adapter, through the MCP SDK client, then
refused every answer: "has an output schema but did not return structured content". The writes still landed.

## The fix

`callUpstream` passes `structuredContent` through. A detached answer also carries it: a cached read returns the
structured part it cached, and a queued write returns an object built from the tool's schema (each required property
with an empty value of its type) plus `queued`, `op` and `key`.

## Proof

`.agents/tests/mcp-gateway-structured.test.sh`: a shaped client that applies the SDK's rule, and the real SDK client when the machine has one. `.agents/tests/mcp-gateway.test.sh` still passes., made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
