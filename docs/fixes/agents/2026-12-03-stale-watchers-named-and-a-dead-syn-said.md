# Agents: stale per-errand watchers are named, and a dead Sýn is said at every stop

**Plan 384, requirements 7 and 8 (phase 3, the report half). Built 2026-12-03.**

## Why

Sýn, the arm's watcher, judges every errand record, so the per-errand watchers armed by `eindri-watch.sh` are no longer
needed for liveness. They were never retired. Measured on the dev machine: 581 stand, and 389 of them are stale. 222
have no errand record, 161 belong to an errand that ended, and 6 have a record that has not moved for a week.
Separately, nothing said when Sýn itself stopped: a dead watcher looked like a quiet house.

## What changed

- `bin/agents/eindri-watch.sh stale [--days N]`: a read-only list of stale watchers with the reason for each.
  `stale --retire --yes` retires them. Without `--yes` it is refused, because retiring is the operator's word.
- `bin/agents/eindri-watch.sh`: the home door (`bin/vault/hoard-lib.sh`) is now also found when the script re-pins
  itself to the main tree from a worktree. Before, `SCRIPT_DIR` became `bin/`, the door was looked for at a path that
  does not exist, and the watcher's state fell back to the tree. The installed copy was not affected.
- `bin/seat/seat-reap.sh`: every stop-hook sweep reads Sýn's heartbeat (`state/.watch.heartbeat`). When it is older
  than `YMIR_SYN_HEARTBEAT_STALE` seconds (default 300), the digest carries a `syn` row saying `DOWN`, with the command
  that raises it.

## Tests

`bin/agents/tests/test_eindri_watch_stale.sh` (new): ended, recordless and still records are stale; a live one is
kept; the report retires nothing; `--retire` alone is refused; `--retire --yes` retires exactly the stale set.

## Waits

The retirement itself, at the operator's word: `bin/agents/eindri-watch.sh stale --retire --yes`.
