# Retire a finished agent

A template. Copy it into your own home and fill in each `<…>`.

## When to use

A worker says it is done and its seat is still open.

## Before you start

- You have the list of seats: `herdr agent list`.

## Steps

1. Check its report names a commit, and that the commit is on the named branch.
2. Check the branch is pushed, or a pull request carries it.
3. Check no question of its own is still open.
4. Only then close the seat and remove the worktree.

## Check it worked

- The work is reachable from the repository without the seat.
- The errand's record says how it ended.

## If it fails

- Work that is only local is not done: push it or say why not.
- Keep the seat when in doubt.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
