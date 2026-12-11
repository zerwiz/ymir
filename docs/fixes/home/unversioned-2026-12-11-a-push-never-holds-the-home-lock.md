# The off-site push never holds the home's writer lock

**Date:** 2026-12-11 · **Component:** home (pull request 1042, the judge's item 1 on head `f1cba4d3b`)

## What was wrong

The home has one writer lock, shared by the heart's door and by `home-sync.sh`. The door's off-site push ran
`home-sync.sh push`, which took that lock and then fetched and pushed **inside it**. With an origin that did not
answer, the lock was held for the whole network timeout: measured 20.2 s, and while it was held a seat's write through
the door could not be applied. The canary's own write (`home-door.sh check`) timed out, was queued, and hung up — the
door log carried `BrokenPipeError` for the caller that had already stopped waiting.

The fault was a kind, not a line: every road that mutates the home's tree had taken the lock for the whole pass,
network included.

- `bin/vault/home-sync.sh ship` — fetch, merge, stage, commit, push, all under the lock.
- `bin/vault/home-sync.sh push` (the door's pusher) — fetch and push under the lock.
- `bin/vault/home-sync-clock.sh` — the heart's hourly pass held the lock across its `git fetch` and its `git push`.

## The fix

- **The lock is for local work only.** `home-sync.sh` now fetches *before* taking it, merges and commits under it, and
  releases it before `push_loop` — which does its push attempts outside the lock and takes it again only for the merge
  a lost race needs (`lock_home` / `unlock_home`). `begin` splits into `begin` (fetch, then `begin_locked`, then
  unlock) and `begin_locked` (the drivers and the merge, called holding the lock), and `ship` and `push` both use it.
- **The clock does the same.** `lock_clock` / `unlock_clock` wrap the records commit and the merge loop; the fetch and
  the push run in the open.
- **A hung-up caller is not a fault.** `server.py`'s `_send` swallows `BrokenPipeError` / `ConnectionResetError`: the
  write is applied or it is not, and the seat's journal sends it again.
- **The pusher can be stopped.** `Pusher` now holds its subprocess in its own session (`start_new_session`) and has
  `stop()`, which ends a push in flight with its children; `serve()` calls it when the door closes. A test could not
  otherwise end a hanging push deterministically.

## Proof

```
bash bin/vault/tests/test_home_lock_off_the_network.sh
  ok   the lock is free while the heart's off-site push (home-sync.sh push) waits in the network
  ok   the lock is free while a ship (home-sync.sh ship) waits in the network
  ok   the lock is free while the hourly clock's pull (home-sync-clock.sh) waits in the network
uv run pytest -q tests/core/test_homedoor.py -k answers_promptly     # 1 passed
bash bin/vault/tests/test_home_sync_dirty_tree.sh                    # 12 ok
bash bin/vault/tests/test_home_sync_tracked_ignored.sh                # 4 ok
bash bin/vault/tests/test_home_sync_from_a_hook.sh                    # 7 ok
```

Both new tests are red on the old code: the shell test reports each road holding the lock across the network, and the
Python case fails with *"the door's write waited for the hanging push"*. The fixture is a listener that accepts and
never answers, so git waits on it exactly as it waits on an absent GitHub.

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1042, errand `rework-1042-f1cba4d`. Source: the
  judge's item 1 on head `f1cba4d3b`.
