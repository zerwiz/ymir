# Usage census — find what is built and not used

## What it is

`bin/ward/usage-census.sh` lists the `bin/` scripts nothing names, and Ymir's units that stand failed on this
machine. Each row takes a verdict: `wire`, `merge` or `retire`.

## Commands

| Command | What it does |
|---|---|
| `bin/ward/usage-census.sh` | print the census |
| `bin/ward/usage-census.sh write` | write it to `hodd/docs/status/usage-census.md` in the home, keeping verdicts |
| `bin/ward/usage-census.sh night` | write, ship it, and file one wake naming the new rows |
| `bin/ward/usage-census.sh new` | refuse a new `bin/` script that nothing calls |

The last one runs in the push wards as `new-door-guard.sh`.

To run it nightly, add this row to the home's `config/cron.yaml`:

    09:45 bin/ward/usage-census.sh night

## What counts as a caller

Any tracked file that names the script: another script, a unit, a cron row, a skill or a document. A folder's
`INDEX.md`, a test and a fix note do not count. Files in a `*.d/` folder or `backends/` are loaded by their folder
and are not judged.

## What it does not measure

MCP tools and skills no session calls, plans that claim progress, and ports nobody reaches.

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written with the tool (plan 416).
