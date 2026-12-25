## seat · unversioned · 2026-12-25 — a screenshot into the seat's own scratchpad is allowed

### Why
Plan 459, fix 4. 14 of 43 Playwright screenshots in 30 days were refused as *outside allowed roots*. Playwright allows a file only inside its output dir or the workspace, and the seat's scratchpad (`<state>/ymir/seats/<id>/tmp/…`) is neither.

`playwright-mcp-launch.sh` now passes `--output-dir` with the seat's **own** state dir. It is derived from `TMPDIR`, which the seat sets under `<state>/ymir/seats/<id>/`. The council (2026-12-25) asked for nothing wider, so there is no sibling seat, no `$HOME` and no unrestricted file access. A `TMPDIR` outside the seats adds no root. `YMIR_PLAYWRIGHT_OUTPUT_DIR` overrides it, and refuses `$HOME`, `/`, `/home`, `/tmp` and a relative path. Screenshots taken without a file name now land in the seat's state dir instead of `<worktree>/.playwright-mcp`.

### Files
- `bin/seat/playwright-mcp-launch.sh`
- `bin/seat/tests/test_browser_door.sh`
