## runtime · unversioned · 2026-12-15 — plan 441: every Claude seat verifies one profile and switches attribution off

### Why

P-0165 and P-0181: a Claude worker's commit was refused at a permission prompt while other Claude workers committed
freely (the permission profile differed from seat to seat), and per-errand Claude settings did not switch AI
attribution off.

### Now

- Both shipped Claude profiles set `includeCoAuthoredBy: false` and `attribution: {commit: "", pr: ""}`;
  `claude_seat.settings()` enforces the same fields for every rendered seat settings file.
- `claude_seat.py verify <settings.json>` (and `claude-seat.sh verify`) checks `defaultMode=dontAsk`, `Bash` allowed,
  raw merge denied and attribution off; `herdr-run.sh` and `einherjar-spawn.sh` refuse a seat whose settings fail
  verification.
- `harness-extensions-install.sh` writes the same attribution switch into the machine's `~/.claude/settings.json`,
  so it holds in every repository, not only Ymir.
- The engine seat records `delivery=` and exports `YMIR_ERRAND_ID`, `YMIR_SMITH`, `YMIR_DELIVERY_MODE` and the smith
  shim PATH into its launch script; it seats hooks in the worktree before launching.

### Verified

`bash tests/test_claude_seat_attribution.sh` (gate `9356-claude-attribution`) ·
`bash tests/test_claude_seat_roles.sh` · `python3 -m unittest` for seat, cli, harness, claude_seat, push_guard and
worktree.

### Files

- `.agents/harnesses/claude-worker.settings.json`, `.agents/harnesses/claude-judge.settings.json`
- `src/ymir_runtime/claude_seat.py`, `src/ymir_runtime/seat.py`, `src/ymir_runtime/__main__.py`
- `bin/seat/claude-seat.sh`, `bin/seat/herdr-run.sh`, `bin/seat/harness-extensions-install.sh`
- `tests/test_claude_seat_attribution.sh`
