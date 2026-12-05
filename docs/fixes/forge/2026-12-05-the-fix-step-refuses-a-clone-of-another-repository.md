# The fix step refuses a clone of another repository, and its brief names its push

**Date:** 2026-12-05 · **Component:** forge · **Found by:** the judge, on PR #998 at `08706c4e6`

## What broke

1. `bin/forge/rework-spawn.sh` read its clone as `${YMIR_REWORK_PROJECT:-$ROOT}`. `judge-merge.sh` hands it
   `clone_of <repo>`, which is empty when the registry names no local clone of that repository. An empty value fell
   back to `$ROOT`, the merge door's own tree, so a pull request in another repository would seat a worker in this
   one and tell it to fetch and push that repository's branch here (`YMIR_REWORK_PROJECT="" … --dry-run` exited 0).
2. The brief declares `Delivery contract: mode=local-only`, whose house meaning is "never push", and the core the
   spawn appends after the brief ends with "DO NOT push", while rule 1 orders `git push origin HEAD:<branch>`.

## The fix

1. `YMIR_REWORK_PROJECT` set but empty is refused: `rework-spawn: no local clone of <repo> is named — set
   local_clone: in the registry or YMIR_REWORK_PROJECT`, exit 1, before any brief is written (a dry run too). Any
   project, including the by-hand fallback to this tree, must also be a git tree whose `origin` is the pull request's
   own repository (`--repo`, else the slug in the pull request's URL); a clone of another repository is refused the
   same way and named.
2. The brief carries one line after the contract: this errand pushes to its own pull request's branch, and the
   core's no-push law does not apply (`.agents/assets/agents/eindri-core.md:19`: a worker "does not push unless its
   brief says so").

## The round trip, recorded

The loop rests on "a worker's push makes a new head". It happened once already, on this pull request:

- `judge-merge` seated worker `rework-998-8c857a5` for head `8c857a5c7` at 2026-12-04T22:53:39Z;
- the worker committed `435c0656a` and `118d4e21f` in its own worktree (its reflog, 22:56:02Z and 22:57:04Z);
- the remote ref `origin/eindri/review-fix-merge` moved `8c857a5c7 → 118d4e21f` by push at 22:57:34Z, before any
  person touched the branch;
- the judge then judged `118d4e21f` as the new head.

## The test

`bin/forge/tests/test_rework_spawn.sh` 38/0: an empty project exits 1, seats nothing, writes no brief and is named as
empty (also under `--dry-run`); a clone of another repository exits 1 and is named; the brief carries the push line.
Mutations bite: restoring the old fallback fails 1 row, dropping the origin match fails 3.
`bin/forge/tests/test_judge_merge.sh` 82/0 (its stub clone now has the pull request's `origin`).

## CHANGE LOG

- 2026-12-05 — written with the fix.
