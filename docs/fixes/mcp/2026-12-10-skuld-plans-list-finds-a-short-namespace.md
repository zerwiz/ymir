# Skuld's plans_list finds a short namespace

**Date:** 2026-12-10 · **Component:** mcp (plan 405, F12)

## What was wrong

`plans_list` with namespace `ymir` matched no shelf (the namespace is `<realm>/ymir`). The empty answer then threw
`LEDGER_HOME is not defined`, because `tools/tickets-mcp/server.mjs` used a name from `ledger.mjs` without importing it.

## The fix

`server.mjs` imports `LEDGER_HOME`. The match moved to `ledger.mjs` as `ledgerMatch`: the whole namespace, a leading
path of it, or any whole segment (the realm or the project), never a fragment of a segment. A namespace that matches
nothing while other shelves hold plans now answers with that count rather than an error.

## Proof

`.agents/tests/tickets-mcp-plans-namespace.test.sh`, made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
