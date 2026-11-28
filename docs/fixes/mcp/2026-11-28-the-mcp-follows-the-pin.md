# The MCP follows the pin

**Component:** mcp (plan 395 item 3)

## What was wrong

A `ymir` MCP server started from a release went on running that release's scripts after `release.sh flip`, until the
harness restarted it.

## What changed

`bin/mcp/pin_root.py`: the server's tree is asked at every use. A server started from a release follows the pin
(`YMIR_RUNTIME_DIR`, else `~/ymir-runtime`). One started from a checkout or a worktree keeps its own tree. The server's
Python and tool list stay those it started with.

## Proof

`bin/mcp/tests/test_pin_root.py`.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
