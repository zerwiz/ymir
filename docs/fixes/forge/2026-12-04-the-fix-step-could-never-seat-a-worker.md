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

## Correction (2026-12-04, the rework of #998) — proved on the real spawn road, and given a return address

The proof above was a stub's, and a stub could not have caught the fourth fault: the real road refused before it
could seat anything, because `einherjar-spawn.sh` resolves a return address and a rework is reached from a clock, where
that resolution finds nothing and exits 2. The address is now passed explicitly. The measurement, the change and the
real `einherjar-spawn.sh --dry-run` of the brief this note's code writes are in
[`2026-12-04-the-fix-step-had-no-return-address.md`](2026-12-04-the-fix-step-had-no-return-address.md); the count in
the proof above is 26/0 after that rework.

## Correction (2026-12-05, the second rework of #998): the numbers this head measures

The counts above are superseded. At this head `bin/forge/tests/test_rework_spawn.sh` is **27 passed, 0 failed**. It
now also asserts that the brief carries the exact `# Task` heading, because the stub applies `einherjar-spawn.sh`'s
own check, and that check (`sed -n '/^# Task/,…'`) accepts any heading that starts with `# Task`. Measured mutations
of `bin/forge/rework-spawn.sh`:

- heading renamed to `# Work`: 15 passed, 12 failed;
- heading renamed to `# Tasks`: 26 passed, 1 failed (the exact-heading row);
- the bound counted per head instead of per pull request: 24 passed, 3 failed.
