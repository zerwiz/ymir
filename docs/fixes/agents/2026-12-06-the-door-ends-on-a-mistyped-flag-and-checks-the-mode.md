# The door ends on a mistyped flag and checks the errand's mode

**Date:** 2026-12-06 · **Component:** agents

## What was wrong

`pr-seal.sh own|seal --repo` with no value looped forever (`shift 2` with one argument). The author's road also ignored the
errand's `mode=`, so a batch or local-only errand on a granted repository could merge its own PR.

## The change

Each value flag needs a value or exits 2. The author's road refuses unless the errand record says `mode=direct-PR`.

## Proof

`bash bin/agents/tests/test_pr_seal_own.sh` adds modes batch, local-only, no-mistakes and none (refused), direct-PR (merges),
and five mistyped doors that end with exit 2.
