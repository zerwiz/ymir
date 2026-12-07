# pi answers without waiting for the session digest

## What went wrong

On a dev seat with 44 Yggdrasil worktrees, a fresh pi session drew nothing and answered nothing for about two
minutes. The operator reported that pi "can't start and chat".

pi itself was healthy: with `pi -ne` it answered at once. The wait came from two places.

1. `gna-pi-watch.ts` ran `bin/time/saga-session-start.sh` with `execFileSync` when the session seated. pi's event loop
   was blocked until the digest ended, and nothing read the digest's output.
2. The digest's `seats` section runs the worktree reaper as a dry run, and that took 46 to 61 seconds. The cost was
   not the network. `content_in()` calls `git merge-tree`, and git ran the repository's `merge=regenerate` driver
   (`.gitattributes`) for every woven file. The driver re-weaves a document, which took about 10 seconds a tree:
   54 s for one branch, 8 ms without the driver. Each tree also made its own `git ls-remote` for `refs/parked/<errand>`.

## What changed

| File | Change |
|---|---|
| `.pi/extensions/gna-pi-watch.ts` | `seatTheSession()` runs the digest with `execFile` in the background. The same 120 s cap applies, and a failure is still printed. |
| `bin/forge/worktree-reap.py` | `content_in()` runs `merge-tree` with `merge.regenerate.driver=false`. A woven file changed on both sides reads as a conflict, so the tree is kept, never reaped on a guess. |
| `bin/forge/worktree-reap.py` | `parked_remote()` asks origin for every `refs/parked/*` once per repository per sweep, not once per tree. `YMIR_WORKTREE_FETCH=off` now skips this lookup as well. |

## Proof

- On the dev seat, the first answer took 74 s with the old extension and 5 s with the new one, each loaded alone with
  `pi -ne -e`.
- The reaper dry run fell from 46 s to 8 s over the same 45 trees, and every verdict matched the old run.
- `python3 -m unittest tests.test_worktree_reap` passes, all 15 tests. The new
  `test_the_content_check_never_runs_the_regenerate_driver` fails on the old reaper.

## CHANGE LOG

- 2026-12-07 — the counsellor seat: written with the fix.
