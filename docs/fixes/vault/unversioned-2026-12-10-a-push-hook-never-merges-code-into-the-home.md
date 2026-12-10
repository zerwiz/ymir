## vault · unversioned · 2026-12-10 — a push hook never merges code into the home

Pushing from a Yggdrasil worktree whose branch was behind main wrote main's new files into the private home. On the
heart it replaced the home's `config/` directory with the code repository's `config` symlink, and three untracked
machine-local files in it were lost. The same push also left an unasked-for "Merge remote-tracking branch
'origin/main'" commit on the pushing branch.

### Cause

The pre-push hook runs `claim-guard.sh`, which runs `claim.sh check --sync`, which runs `home-sync.sh begin`, which
runs `git -C "$HOME_DIR" merge origin/main`. Inside a linked worktree's hook git exports `GIT_DIR`. `-C` only
changes the directory, so the merge ran in the pushing worktree's repository, with the home as its work tree.

### What changed

- `bin/vault/home-sync.sh` and `bin/agents/claim.sh` clear git's repository-local variables
  (`git rev-parse --local-env-vars`) before they touch the home, so `git -C <home>` always means the home.

### Proof

`bin/vault/tests/test_home_sync_from_a_hook.sh` pushes from a real linked worktree whose pre-push hook calls
`home-sync.sh begin`. On the old code it fails three ways: the code repository's files land in the home, the home is
not synced, and the pushing branch gains a merge commit. With the fix all seven cases hold.
`test_home_sync_dirty_tree.sh`, `test_home_sync_tracked_ignored.sh` and `tests/test_claims_ledger.sh` still pass.

## CHANGE LOG

- 2026-12-10 — written by the heart's PR loop (forseti), after the home's `config/` was found replaced at 18:35.
