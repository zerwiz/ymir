# The claude-only run broke the line a test reads

**Date:** 2026-12-13 · **Component:** eir · **Found by:** `bin/seat/tests/test_pi_door_path.sh`, after the first commit of
the three-owed-surfaces repair.

## What broke

Adding `--only claude` to `bin/seat/harness-extensions-install.sh` rewrote the first line of the installer's first
harness section. That test lifts the installer's functions out of the file and stops at that line, so it took the
section's body with it and failed.

## The fix

The line keeps its old opening; the `--only` condition follows it. The test passes, 13 of 13.
