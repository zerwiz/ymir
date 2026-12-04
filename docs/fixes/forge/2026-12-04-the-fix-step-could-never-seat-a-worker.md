# The fix step could never seat a worker

**Date:** 2026-12-04 · **Component:** forge

## What was wrong

`bin/forge/rework-spawn.sh`, as first opened in #998, was proved only with `--dry-run`, which stops before the spawn.
The real road failed every time, for three reasons:

1. **No `# Task` section in the brief.** `einherjar-spawn.sh` judges the errand by the brief's `# Task` text
   (worth-a-smith) and refuses a brief that has none, so every spawn exited 1 and the items waited for a person.
2. **The project was the pin.** `judge-merge` runs from the release folder, so `PROJECT` defaulted to a folder that is
   not a git working tree, and the spawn refuses to cut a worktree from it.
3. **The bound did not bound.** Attempts were counted per head, but every worker's push makes a new head, so a rework
   that never converges would seat a fresh worker on each head forever.

Smaller: the brief was written under a path derived by hand (not the `hoard_data_dir` the spawn reads), the same errand
id was reused for every attempt (the spawn refuses a second seat with a live id), the pull request's metadata went
through one shared scratch file, and the brief told the worker to `git checkout` a branch from inside a worktree that
already sits on a branch of its own.

## The change

- The brief carries `Delivery contract: mode=local-only`, a `# Task` section with the judge's items verbatim, and a
  `# Rules` section; the worker detaches onto `origin/<branch>` and pushes `HEAD:<branch>`.
- `judge-merge` passes `YMIR_REWORK_PROJECT=$(clone_of "$repo")`; `rework-spawn` refuses a project that is not a git
  working tree and says which variable to set.
- At most three workers per **pull request**, across heads; a second call on a head that already has a worker waits.
- The errand id is `rework-<pr>-<head7>`; state and data come from the same `hoard_*_dir` roots as the spawn.
- A missing or non-numeric pull request number is a usage error before anything is read.

## Proof

`bin/forge/tests/test_rework_spawn.sh` mocks `gh` and the spawn road (the stub applies the spawn's own brief checks):
16/0. With `# Task` renamed it fails 8 of 16; with the bound per head again it fails 3 of 16. Gate row
`9220-rework-spawn`.
