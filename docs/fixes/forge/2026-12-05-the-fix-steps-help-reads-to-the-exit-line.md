# The fix step's help reads to the exit line

**Date:** 2026-12-05 · **Component:** forge · **Found by:** the judge, on PR #998 at `c6142cfef`

## What broke

`bin/forge/rework-spawn.sh --help` printed a fixed range of header lines (`sed -n '2,24p'`). The header had grown
to line 27, so the help stopped in the middle of step 4 and dropped step 5 and the exit codes, while the fix note
said it printed through the exit line.

## The fix

The help prints from line 2 through the `# Exit:` line, found by pattern (`sed -n '2,/^# Exit:/p'`), so a line added
to the header can no longer cut it short.

## The test

`bin/forge/tests/test_rework_spawn.sh` asserts that `--help` carries the `Exit:` line and step 5 (29/0).

## CHANGE LOG

- 2026-12-05 — written with the fix.
