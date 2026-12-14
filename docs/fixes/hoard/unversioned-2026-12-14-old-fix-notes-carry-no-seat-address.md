# Old fix notes carry no seat's address

**Date:** 2026-12-14 · **Component:** hoard (published records)

## What was wrong

The private scan reported 26 findings in the public tree. 23 were in six fix notes from early November and one
migration comment. They quoted one seat's own paths (an absolute home directory) and its Windows machine name as
measured output. A machine name and a home path belong in the home, never in this public repository (RULES/04).

The other three findings were the guards' own detection patterns, including a documented example key. They are
correct and stay.

## The fix

- The absolute home directory in those notes now reads `~/`.
- The Windows machine name now reads `<windows-machine>`.
- Nothing else in the notes changed: each still records what was measured and fixed.

## Proof

`git grep -n -E "/home/<user>/|DESKTOP-" origin/main -- docs/fixes .agents/migrations` names no file on this
branch, and `bash -n` passes on the migration.
