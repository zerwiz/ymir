# The apps door never prunes a release a live process runs from

**2026-12-14.** Bilskirnir answered `500 Internal Server Error` for every page. Its server (`node dist/index.js`)
had been raised from release `7ec73d5d0352`, and later updates moved `current` and `previous` past it. `prune()`
keeps only `current`, `previous` and the newest others up to three, so it deleted that release while the server
still ran from it: the process kept its port, but `web/dist/index.html` was gone (`ENOENT` in its `server.log`, its
cwd shown as `(deleted)`). The fleet loop restored it by restarting `bilskirnir.service`.

`bin/apps/apps.py` now asks `releases_in_use()` before pruning: a release that any live process has as its working
directory, its binary or a path on its command line is spared. It is pruned on a later update once nothing runs
from it. The restart after a flip is unchanged; this only stops the prune from pulling the floor from under a
process the restart did not reach.

**Proof:** `python3 bin/apps/tests/test_apps.py` (16 checks), with the new
`test_prune_spares_a_release_a_process_runs_from`: a process sits in the first release through five updates and
the release survives; after it ends, the next update prunes it.

## CHANGE LOG

- **2026-12-14** — written by the fleet loop on the heart. Source: Bilskirnir's 500 on 2026-12-14.
