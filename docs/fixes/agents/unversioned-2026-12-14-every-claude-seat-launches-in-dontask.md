## agents · unversioned · 2026-12-14 — every Claude seat launches in dontAsk

The liveness sweep woke the helm with "ALIVE BUT REFUSED EVERY TOOL" for seats that were working, and re-seated judges
could sit at a permission dialog. `bin/agents/einherjar-spawn.sh` (the road every judge takes) launched Claude with
`--permission-mode acceptEdits`, while `bin/seat/herdr-run.sh` uses `dontAsk` and `bin/agents/eindri-revive.sh` reads
any other mode as a seat that lost its permissions.

### What changed

- `einherjar-spawn.sh` launches Claude with `--permission-mode dontAsk`, and writes the seat's own settings file (the
  role's profile plus one allow per MCP server) where the revive door looks for it, so a revived judge stays a judge.
- `src/ymir_runtime/harness.py` carried a second, unreachable Claude branch still saying `acceptEdits`; it is gone.

Test: `tests/test_claude_seat_roles.sh` (two new cases, both fail on the code before this change).
