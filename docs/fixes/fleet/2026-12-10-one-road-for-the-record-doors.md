# One road for the record doors

**Date:** 2026-12-10 · **Component:** fleet (plan 405, F7)

## What was wrong

One seat's pi pointed snotra straight at the heart while another went through its gateway. Neither choice was
written down, and `wire_mcp` only ever wrote gateway URLs into one of pi's two files (`mcp-adapter.json`, not
`mcp.json`). On 2026-12-10 the Allfather chose the heart's tailnet doors for every seat's record MCPs.

## The fix

One resolver in `bin/fleet/fleet-ensure.sh` (`record_wiring`) both checks and writes, so the two cannot disagree.
The road is one knob, `YMIR_RECORD_ROAD`:

| Value | Record MCP URL |
|---|---|
| `heart` | `http://<the heart's tailnet address from the fleet registry>:<port>/mcp` |
| `gateway` | `http://127.0.0.1:<gateway port>/mcp/<door>` (the cache and journal when the heart is dark) |
| `auto` (default) | `heart` whenever the registry names the heart's tailnet address, the heart included; else `gateway` |

This follows the council's word in plan 405 (§A): one road to the record for every seat, generated from the registry and never written by hand. On the heart road no gateway journal stands between a seat and the heart, so a write fails while the heart is dark; the seat reads its local copy and writes nothing. Both pi files get the same four doors (well, bolthorn, skuld, snotra), and
every other server in them is kept. `--well-url` and `FLEET_SNOTRA_URL` still override one door. The ssh forward is
raised only on the gateway road. New verbs: `fleet-ensure.sh wire` and `wire --check` (exit 1 on drift, one row per
door). `status` runs the check.

## Proof

`bin/fleet/tests/test_fleet_ensure_record_doors.sh` (step 3), made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
