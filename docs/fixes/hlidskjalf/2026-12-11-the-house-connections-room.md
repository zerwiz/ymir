# The House gate's Connections room: every MCP connection, and a sign-in button

**Component:** hlidskjalf · the House gate · bin/pi (the sign-in door)

## What was missing

Plan 259 §15.8: *"MCP connections with a sign-in button in the chat"* stood as **partly**: the record doors were
wired (plan 405, PR #1023) and pi-mcp-adapter could sign in to an OAuth server, but only from inside a pi
session (`/mcp-auth <name>`). No surface showed which connections answer, and a server that needed a sign-in
said so only in a terminal.

## What changed

- **The Connections room** (`server/house/rooms/40-connections.ts`, `src/gates/house/Connections.tsx`): every
  server from `~/.pi/agent/mcp.json` and `mcp-adapter.json`, described without a secret (header names only, a
  URL without its query, a command by its file name); its state from the adapter's own `doctor --json`, run in
  the background and remembered two minutes; the record doors and journal from `bin/bridge/mcp-gateway.sh
  status --json`. Each state is drawn its own way (connected, down, needs a sign-in, turned off, checking).
- **`bin/pi/mcp-signin.mjs`** (new door, with its card): loads the pi-mcp-adapter pi already carries, reads the
  server from the same config, runs the adapter's own `authenticate` and prints the authorization URL as one
  JSON line, then waits for the browser to reach the adapter's loopback callback. The tokens stay in the
  adapter's store. A record door (token by reference) and a local command are refused a sign-in, with the
  reason.
- The adapter is found through pi's own package list; node is the one on PATH, else the gate's runtime.
- House cloth: the *down* tag's red text read 4.11:1, now bone on a danger ground; a long panel title wraps
  between words at 390 px instead of overflowing (it had been set to never wrap in item 3).

## Proof

- `bun test server/house/ tests/house-cloth.test.ts` in `apps/hlidskjalf`: all pass. The Connections tests run an
  in-test OAuth-protected MCP stub and a scratch HOME: no secret in any answer (a query token, an env token);
  record doors and local commands refused a sign-in; and **a full sign-in through the room** — the address from
  the real adapter, a fetch that follows the stub's redirect to the adapter's loopback callback, then *done ·
  authenticated*.
- `npx tsc --noEmit`: clean. `card-guard.sh --enforce`: every new door carries a card.
- In a real browser over DevTools (gate API and Vite from this worktree):
  - **Real data, read-only:** 13 connections — the four record doors *connected* by door token, the A2A bridge
    *down* (its launcher points at a release that is gone — a real fault on this seat, shown, not mended here),
    two remote servers *down* (did not connect within 15 s), the rest connected; the gateway *attached*,
    journal 0. Screenshots at 1440 (full page) and 390 (cards, nothing overflows). Accessibility pass:
    5 controls, none unnamed, none under 44 px, 124 text elements, none under AA.
  - **The sign-in button, end to end, on a scratch HOME whose config names a local OAuth stub:** *needs a
    sign-in* → *Sign in to stub* → *Open stub's sign-in page* → the new tab reached the adapter's *Authorization
    Successful* page → the room said *stub is signed in* → *Check every connection now* → **connected · 1 tool**.

## Not done

- No live sign-in against an outside provider: the proof used a local stub so no service was touched.
- No proof from a release on a second machine (the fleet roads are down).

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 4): written with the change.
