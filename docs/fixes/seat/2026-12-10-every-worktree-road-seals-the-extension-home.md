# Every worktree road seals the extension home

**Date:** 2026-12-10 · **Component:** seat (plan 405, F5)

## What was wrong

An errand's worktree was made by `herdr-run.sh`'s re-attach road, a plain `git worktree add` for a branch that
already existed. That road skips the sparse exclusion `yggdrasil.sh create` applies, so the worktree carried its own
`.pi/extensions` beside the settings-named tree, and a pi seated there loaded every extension twice. The gate that
should have said so, `valknut-load.sh --check`, died first on `YMIR_RUNTIME_ROOT: unbound variable`.

## The fix

- `valknut-load.sh --check` resolves the runtime root through `bin/seat/runtime-root.sh` instead of assuming it is
  exported, so it runs to its verdict and names the worktree's second home.
- `valknut-load.sh --seal` applies the sparse exclusion to a linked worktree that carries its own `.pi/extensions`.
  It judges the worktree itself, so a pinned runtime hides nothing. It is idempotent, does nothing in the seat tree,
  and refuses when the worktree's extensions carry local edits.
- `herdr-run.sh`'s re-attach road calls `--seal` on the worktree it makes.

Two failures in `.agents/tests/pi-extensions.test.sh` predate this change and fail the same way on `main`: a stale
`.pi/shared/extensions/` mention in the harness asset, and `--check` inside a sparse worktree on a seat whose pi door
is not seated.

## Proof

`bin/seat/tests/test_valknut_worktree_seal.sh`, made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
