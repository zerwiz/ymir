# The desktop indexer stays out of build output, by one step the operator runs

## What went wrong

GNOME's LocalSearch (localsearch-3) ran at about 90% of a core for 8 days on a dev box. It indexes the whole
home; a folder holding `.git` is skipped by its own default, but cargo `target/` dirs, `node_modules/`, Python
venvs and caches outside a git tree, and worktree parents, were walked again as every build rewrote them.

## What changed

`bin/desktop/indexer-exclude.sh` adds `CACHEDIR.TAG` to `ignored-directories-with-content` (cargo target
dirs, venvs and pytest caches all write that marker) and `target node_modules .venv .yggdrasil *-wt` to
`ignored-directories`. It only adds, never removes; it writes only with `--apply`; it records a dated line with
the undo command in the changelog the operator names (`--changelog <file>`), never a guessed one. Without the
indexer's schema it says SKIP.

## Proof

`bin/desktop/tests/test_indexer_exclude.sh` (a fake gsettings), gate `indexer-exclude`. On the dev box the
default run shows the two additions and writes nothing.

## CHANGE LOG

- 2026-12-03 — written with the step.
