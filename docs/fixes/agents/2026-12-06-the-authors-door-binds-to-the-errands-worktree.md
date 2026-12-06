# The author's door binds to the errand's own worktree

**Date:** 2026-12-06 · **Component:** agents

## What was wrong

Review of the author's road found that a branch name alone proved ownership, and `git symbolic-ref` can set it.

## The change

`pr-seal.sh own` now needs the caller's git top level to be the worktree recorded in the errand's meta, on the PR's head
branch, and, where the seat knows its errand id, that id. The rule, core and feature texts carry dated change-log entries
and name what the road supersedes. These are script checks: environment and records are not a credential fence.

## Proof

`bash bin/agents/tests/test_pr_seal_own.sh` — adds a forged HEAD in another worktree and a seat of another errand.
