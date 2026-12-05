# A worker has a work mode and a permission mode

**Date:** 2026-12-04 · **Component:** agents · **Found by:** plan 395 item 10

## What broke

Every worker was seated alike. A reviewer or a researcher could edit code, and nothing in its brief said it should not.

## The fix

`eindri-start.sh --work plan|build|review|research --perm ask|auto-edit|dont-ask` validates the pair, exports
`YMIR_WORK_MODE` and `YMIR_PERM_MODE`, and writes a `## Mode` paragraph into the brief. `bin/agents/mode-guard.sh check`
is the one door that decides: review and research may write only their own report, plan only the plan, and the work
mode is a wall that no permission moves. Neither flag given changes nothing.

## The test

`bin/agents/tests/test_mode_guard.sh` (18), including that `eindri-start.sh` refuses a bad mode before seating anything.

## Not done

Seating the check in each harness's tool hook (Claude Code, pi, OpenCode): the door decides, the hooks do not yet call it.

## CHANGE LOG

- 2026-12-04 — written with the fix.
