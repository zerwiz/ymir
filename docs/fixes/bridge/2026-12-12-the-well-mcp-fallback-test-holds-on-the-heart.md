# The well-MCP fallback test holds on a seat where the engine is installed

**Date:** 2026-12-12 · **Component:** bridge · **Found by:** the heart's update loop, which held main `b19c18aed`
as unproven: `bin/gates/ci-verify.sh` failed `well-mcp-lean`

## What broke

Case 3 of `bin/bridge/tests/test_well_mcp_lean.sh` checks that `well-mcp-serve.sh` falls back to the plain
`engram-mcp` when the engine does not import. It made "the engine does not import" by passing
`YMIR_ENGRAM_PYTHON=python3`. On the heart, the system `python3` imports `engram.mcp_server` from the user's
site-packages, so the wrapper rightly ran the real engine and the case read `not ok - fallback:`. The update loop then
refused every main from #1099 on. That left the pin two merges behind, and the judge-seat fix (#1114) never arrived.

## The fix

The case now passes an interpreter that cannot import the engine by construction (a stub that exits 1). The wrapper
is unchanged: it was right.

## Test

`bash bin/bridge/tests/test_well_mcp_lean.sh`: 7 of 7 pass on the heart, where main's copy fails case 3.
