# The heart publishes its record doors on the tailnet

**Date:** 2026-12-10 · **Component:** fleet (plan 405, F3)

## What was wrong

The heart's record doors (well, cards, skills, tickets, meetings) bind loopback only, so no other seat could reach
them unless its ssh forward (`bin/bridge/heart-doors.sh`) was up. On the heart the doors were then published by hand
with `tailscale serve`, and nothing would do it again on a fresh heart.

## The fix

`bin/fleet/fleet-ensure.sh doors [--fix]`, also run at the end of `ensure` and in `status`. On a seat whose roles
include `heart`, each door is published with `tailscale serve --bg --tcp <port> tcp://127.0.0.1:<port>`: tailnet
only, never funnel, never a wide bind. The ports come from the knobs the gateway already reads
(`YMIR_MCP_WELL_PORT`, `YMIR_CARDS_PORT`, `YMIR_MCP_SKILLS_PORT`, `YMIR_MCP_TICKETS_PORT`, `YMIR_MCP_SNOTRA_PORT`), or
the whole list from `YMIR_HEART_TAILNET_DOORS`. It is idempotent. With tailscale absent, or without operator rights,
it is a clean skip with the remedy (`sudo tailscale set --operator=$USER`). `YMIR_HEART_TAILNET_SERVE=0` publishes
nothing. `status` prints one row per door: `served` or `absent`.

**A door with no credential.** These doors answer an MCP handshake with no token, so any tailnet peer can use
them. The tailnet's ACL is now their only wall. The ward (`bin/ward/security-audit.sh`) measures kernel wide binds
and does not yet read `tailscale serve status`, so it cannot see these doors. That gap is named here and in the
PR, for the Allfather to decide.

## Proof

`bin/fleet/tests/test_fleet_ensure_record_doors.sh` (step 1), made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.

**Superseded the same day (plan 194):** what is published is now the token ward in front of each door, never the door. See `docs/fixes/ward/2026-12-10-every-tailnet-door-asks-for-a-token.md`.
