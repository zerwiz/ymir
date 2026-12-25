## seat · unversioned · 2026-12-25 — the browser output root can only narrow inside the seat

### Why
The judge's review of PR #1309, item 3. `playwright-mcp-launch.sh` refused only the literal roots `$HOME`, `/`, `/home` and `/tmp`, then passed any other absolute `YMIR_PLAYWRIGHT_OUTPUT_DIR` as `--output-dir`. The judge saw `$HOME/.ssh` and `$HOME/..` both accepted as file roots. A sibling seat's dir would have passed the same way.

The override is now made canonical (`realpath -m`: every `..` and symlink resolved) and must lie inside this seat's own state dir, which is canonicalized too. It may narrow the root and never widen it. Outside a seat it is refused. The default, the seat's own dir, is unchanged. The new tests cover `$HOME/.ssh`, `$HOME/..`, a sibling seat by name and by `..`, a symlink inside the seat that points at `$HOME/.ssh`, and an override named outside a seat. They also cover a dir inside the seat, which is allowed and named canonically.

### Files
- `bin/seat/playwright-mcp-launch.sh`
- `bin/seat/tests/test_browser_door.sh`
