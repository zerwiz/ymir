# A stopped local-ci pass takes its running command down with it

**Date:** 2026-12-13 · **Component:** forge · **Found by:** the judge on PR #1130

## What broke

A local-ci pass runs its work as a chain: `heavy-slot.sh`, then `local-ci.sh _job`, then a subshell, then
`timeout`, then the configured command. On INT, TERM or HUP, the pass and `heavy-slot.sh` each sent TERM to their
direct child only. The pass gave its lock back and left, but the subshell, `timeout` and the command lived on
under init. The next pass then took the lock and ran beside a command that was still running. A process-group
kill would not have fixed it either, because `timeout` moves itself into its own group.

## The fix

`bin/forge/local-ci.sh` and `bin/heavy-slot.sh` read the whole process tree under the child first (`pgrep -P`,
parents first), then send TERM to every process in it. Reading first means no parent outlives the read and starts
another step.

## Proof

`bin/forge/tests/test_local_ci.sh` test 12 now records the configured command's pid and checks that it is gone
after a TERM to the pass. It fails on the old code (30 passed, 1 failed) and passes on the new (31 passed, 0 failed).
`bin/engine/tests/test_heavy_slot.sh` 20/0 and `bin/agents/tests/test_pr_seal_local_ci.sh` 10/0.
