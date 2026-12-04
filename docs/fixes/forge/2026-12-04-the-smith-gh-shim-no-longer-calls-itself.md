# The smith `gh` shim no longer calls itself

**Date:** 2026-12-04 · **Component:** forge · **Law:** `RULES/08-delivery-gate.md`

## What was wrong

`bin/forge/smith-bin/gh` named itself with a logical `pwd`, but `real_gh()` compared each PATH
directory with `pwd -P`. Reached through a symlink (the runtime pin is a symlink to a release
directory, and `--install` makes `<dir>/gh` a symlink to the shim) the two spellings never matched.
`real_gh()` then returned the shim itself and the shim `exec`ed itself forever. One orphaned
`gh pr view` ran for 7.5 days on a machine, at about 2000 process starts a second on a full core.

## What changed

1. **Canonical comparison.** The shim resolves itself once with `readlink -f` and skips every PATH
   candidate whose `readlink -f` is the same file, so a pin path, an `--install`ed symlink and a chain
   of symlinks are all recognised as the shim.
2. **A recursion guard.** The shim exports `YMIR_SMITH_GH_DEPTH=1`. Entered again with it set, it
   refuses with exit 2 and a plain message, so a future path bug stops at the second entry.
3. The older copy `bin/forge/smith-gh` carried the same two lines and gets the same change.

## Proof

`bin/forge/tests/test_smith_gh_recursion.sh` runs the shim through a symlinked directory, through an
`--install`ed symlink and a symlink chain, with a stub real `gh` later on PATH (the stub is reached
exactly once), with no real `gh` (exit 2, no hang) and with the guard variable set (exit 2). Every row
runs under `timeout`. It passes 7 of 7 on the fixed shim; on the old shim 6 of 7 time out.
`test_smith_gh.sh` still passes.

The new test is a door of its own: it is executable and has its row in `bin/forge/INDEX.md`.
