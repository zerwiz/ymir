## runtime · unversioned · 2026-12-15 — one Claude launch mode for the seat and the liveness check

Plan 439: a judge re-seated, or a seat launched in another mode, could disagree with the liveness check about what
its permissions were (P-0122, P-0125, P-0162).

### What changed

- `.agents/harnesses/claude-seat.mode` holds the one mode (`dontAsk`).
- `src/ymir_runtime/claude_seat.py` reads it (`permission_mode`, CLI `mode`), and `bin/seat/claude-seat.sh` exposes
  it (`mode`, `args`); `src/ymir_runtime/harness.py`, `bin/agents/einherjar-spawn.sh` and `bin/agents/eindri-revive.sh`
  launch and check with that same value instead of a hard-coded literal.

Test: `bin/forge/tests/test_rework_commits.sh` (gate `verdict-record`) proves the mode file, `claude-seat mode`, the
launch shape and the detector agree, and `tests/test_claude_seat_roles.sh` still passes.
