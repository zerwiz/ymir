# The gateway test starts THIS tree's gateway, not the seat's

**Date:** 2026-12-10 · **Component:** mcp (plan 405, F4 — the review's item 2 of 3)

## What was wrong

`.agents/tests/mcp-gateway-structured.test.sh` started the gateway with `bash "$GW" serve` and nothing else. `$GW` is
`bin/bridge/mcp-gateway.sh`, which resolves `ROOT` from `BROKK_ROOT_OVERRIDE`, and every seat shell exports that
pointing at the **primary checkout**. So in a sealed worktree the test loaded main's
`tools/mcp-gateway/server.mjs` while the test's own tree carried the fix, and it read 6 of 7 `not ok - … has an output
schema but did not return structured content`. In the primary checkout it would have passed after the merge while
testing a tree other than the one under test — the worse half of the same fault.

## The fix

Line 124 now starts the gateway with `BROKK_ROOT_OVERRIDE="$ROOT"` beside the state and port overrides, with a comment
saying why. `$ROOT` is the test's own tree (`dirname "${BASH_SOURCE[0]}"/../..`), so the file under test is always the
file this tree ships.

## Proof

Run in a plain seat shell — no env override set by hand — inside the worktree:

```
bash .agents/tests/mcp-gateway-structured.test.sh
```

Before: 6 `not ok`, `FAILURES`. After: `ALL PASS` (7/7, the real MCP SDK client included).

## CHANGE LOG

- **2026-12-10** — written by the rework errand `rework-1023-81f3482` on PR #1023, at Forseti's rework item 2. Source:
  the review `state/eindri-reports/pr-zerwiz--ymir-1023-review.md`.
