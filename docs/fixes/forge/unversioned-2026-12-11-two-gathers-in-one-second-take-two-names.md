# Two gathers in one second take two names

**Date:** 2026-12-11 · **Component:** forge · **Found by:** the features council, ruling of 2026-12-11

## What broke

`.agents/tests/gather.test.sh` was red: its scratch tree lacked `bin/forge/warden-lib.sh`. With that mended it showed a
real fault: a batch is named by the second, so a second gather in the same second was refused (`worktree already exists`).

## The fix

`gather.sh` takes the next free name (`gather-<stamp>-2`). The test copies the warden library and stands in only its two
outside answers (the fleet registry and `gh api user`).

## The test

`.agents/tests/gather.test.sh`, all passed, twice in a row, including the second batch's own name.

## CHANGE LOG

- 2026-12-11 — written with the fix.
