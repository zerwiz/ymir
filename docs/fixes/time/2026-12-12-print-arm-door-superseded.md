# The --print-arm door: kept on its branch, superseded on main

**Date:** 2026-12-12 · **Component:** time · **Found by:** the trouble panel (an errand branch held work on no remote)

## What this branch holds

`f27865017` gave `saga-session-start.sh` a `--print-arm` mode, so that `test_dead_arm_lease.sh` could prove the
dead-lease rule against the real head. Before it, the test could not reach the line it guarded.

## Why it does not land

Main solved the same problem another way: its `test_dead_arm_lease.sh` loads `head_arm` straight from the head and
feeds it a stub `rodd-arm.sh who`, so the rule is proved where it lives without a new door. Cherry-picked onto main,
the commit conflicts only in that test, and main's version already covers the case. The branch is pushed so the work
is kept, not lost. Nothing on main changes.

## Test

None added. Main's `bin/time/tests/test_dead_arm_lease.sh` is the guard.
