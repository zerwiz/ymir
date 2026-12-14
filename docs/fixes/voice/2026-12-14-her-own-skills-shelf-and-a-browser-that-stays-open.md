# Rödd's assistant has her own skills, and her browser stays open between calls

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.**

- The voice assistant had tools but no written steps of her own, and nothing in her opening context said what she
  could do.
- Her MCP adapter started a new process for every call. With the Playwright server that is a new browser each time:
  `browser_navigate` opened a page that was gone before `browser_snapshot` or `browser_click` could reach it.
- `browser_snapshot` and `browser_find` counted as calls that change things, so looking at a page asked for a yes.

**What changed.**

- `bin/voice/voice_skills.py` reads her shelf (`$YMIR_HOME/state/voice/skills/`). A new `skills` tool lists and reads
  it, its description carries the index, the toolbox serves that description fresh, and `head-proxy.py` refreshes it on
  every turn of an online head.
- `voice_mcp.py` keeps the `playwright` server (or any declared with `"keep": true`) running for the life of the
  toolbox, and starts it again if it dies.
- `browser_snapshot`, `browser_find`, `browser_network_requests` and `browser_network_request` run without a yes. With
  a `filename` they write a file and ask, as before.

**Limit.** With a local head the index is refreshed only when the window reloads; `skills()` still lists the shelf as
it is.

**Proved.** `bin/voice/tests/test_voice_skills.sh` (15 checks, a fake server). Against the real Playwright server, on a
local test page, 24 of its 25 hands worked through `voice_mcp.call`; `browser_run_code_unsafe` was not run.
