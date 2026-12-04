# The smith `gh` recursion guard is keyed to the process

**Date:** 2026-12-04 · **Component:** forge · **Law:** `RULES/08-delivery-gate.md`

## What was wrong

The first recursion guard exported `YMIR_SMITH_GH_DEPTH=1`. The real `gh` and everything it runs
inherited it: extensions, aliases, and the pre-push hook that runs during `gh pr create` and calls
`gh` again. Each of those nested calls was refused with exit 2 and a message saying the shim had
re-entered itself, which was false.

## What changed

The guard compares a pid, not a counter. The shim refuses only when `YMIR_SMITH_GH_PID` already equals
its own `$$`, then exports `YMIR_SMITH_GH_PID=$$`. `exec` keeps the pid, so a shim that execs itself is
still caught, and a nested `gh` is a new process with another pid and passes. Both copies of the shim
(`bin/forge/smith-bin/gh` and `bin/forge/smith-gh`) carry the change, and the code comment now says
what the guard keys on. The unrelated drift in `bin/collab/INDEX.md` was reverted.

## Proof

`bin/forge/tests/test_smith_gh_recursion.sh` gains a row where a stub real `gh` calls `gh` again and the
inner call reaches the stub (2 hits, exit 0). The self-loop row still exits 2 with no hang. It passes
8 of 8, and `test_smith_gh.sh` passes 34 of 34.
