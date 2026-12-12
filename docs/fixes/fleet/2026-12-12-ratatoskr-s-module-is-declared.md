## fleet · 2026-12-12 — Ratatoskr's module is declared, so `npm ci` in ~/.fleet no longer wipes it

### Why

`ratatoskr.service` on the heart failed ten times and systemd gave up: `error: Cannot find module '@a2a-js/sdk' from
'/home/<user>/.fleet/packages/a2a/ratatoskr/server.ts'`.

`packages/a2a/ratatoskr/server.ts` imports `@a2a-js/sdk`, but no `package.json` in the repository's history ever declared
it. It ran on the heart from a hand install made in September. `bin/fleet/fleet-ensure.sh` installs `~/.fleet`'s modules
with `npm ci` from `tools/tickets-mcp/package.json` and its lockfile, which named only the MCP SDK and zod. When that
lockfile changed (11 December), `npm ci` emptied `node_modules`, and the hand-installed module was gone. The install
check looked only for the MCP SDK, so it called the seat whole.

### What changed

- `tools/tickets-mcp/package.json` and its lockfile declare `@a2a-js/sdk` `1.3.0` (it brings only `jose`; its database
  and server peers are optional and are not installed).
- `bin/fleet/fleet-ensure.sh` reinstalls when any declared dependency is missing, not only the MCP SDK.
- New gate `fleet-doors-deps` (`bin/fleet/tests/test_fleet_doors_deps.sh`): it reads the door rows from
  `fleet-ensure.sh` itself, and every bare import of a deployed door must be declared and locked in the manifest.

### Proof

- The gate fails on `main` (`packages/a2a/ratatoskr/server.ts imports @a2a-js/sdk, which … does not declare`) and passes
  with this change.
- In a scratch copy, `server.ts` with `@a2a-js/sdk@1.3.0` boots and serves its card (`ratatoskr: heart node on
  127.0.0.1:<port> — card + JSON-RPC live`). With `0.3.14` it does not boot (`Export named 'Role' not found`).
