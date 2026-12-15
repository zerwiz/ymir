# The folder indexes follow the new doors

**Date:** 2026-12-15 · **Component:** runtime · **Plan:** 435

## Why

The pre-push weave rewrites each folder's `INDEX.md` and the capability rows from the tree. This branch adds
`bin/engine/flip-settle.sh`, its test and four gates, so the generated registers moved with them.

## What changed

Only generated registers: `bin/**/INDEX.md` and `.agents/assets/agents/capabilities/*.md`. They are committed so
CI's inventory read sees the same rows the tree holds.

## Test

`bin/gates/inventory.sh` re-derives every register; the pre-push guards pass on this range.

## CHANGE LOG

- 2026-12-15 — written with the change.
