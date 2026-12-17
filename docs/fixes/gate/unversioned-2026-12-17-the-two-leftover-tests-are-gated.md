# 2026-12-17: the two leftover tests are gated, and the stale allow-list line is gone

**Component:** gate · **Found by:** review of PR 1296 and its red `every-test-runs` gate

## What was wrong

- `bin/mcp/tests/test_errand_close.py` was added with no gate running it.
- `bin/forge/tests/test_utgard_remote.sh`, added on main with the `utgard-remote` door, was unlisted, so
  `bin/gates/tests/test_every_test_runs.sh` refused with
  `UNLISTED test: bin/forge/tests/test_utgard_remote.sh`.
- The gathered branch also added a `claude/claude-sonnet-5-5` entry to the model allow-list in
  `tests/test_relaunch_one_seat.sh`. Main's 2026-12-14 note `unversioned-2026-12-14-the-reap-test-rests-on-the-door.md`
  explicitly dropped that entry; the base passes 6 ok, 0 failed without it.

## The fix

- Added one gate file per test under `bin/gates/checks.d/`:
  `9199-mcp-errand-close.sh` (`mcp-errand-close`) and `9332-utgard-remote.sh` (`utgard-remote`).
- Reverted `tests/test_relaunch_one_seat.sh` to main's text (no sonnet allow-list entry).
- Corrected the earlier gathered note under `docs/fixes/gates/` that claimed an `evidence` argument and a
  2/3 failing `test_relaunch` against the base; neither is true, and it now points to the accurate notes.

## Proof

- `python3 bin/mcp/tests/test_errand_close.py` — 8 checks pass.
- `bash bin/forge/tests/test_utgard_remote.sh` — 10 ok, 0 fail.
- `bash tests/test_relaunch_one_seat.sh` — 6 ok, 0 failed.
- `bash bin/gates/tests/test_every_test_runs.sh` — 0 unlisted, 0 multi-owned.

## CHANGE LOG

- 2026-12-17 — wired both tests into gates, reverted the stale allow-list entry, replaced the inaccurate note.
