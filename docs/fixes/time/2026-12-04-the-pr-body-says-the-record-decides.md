# The pull request's body says the record decides, not herdr's `done`

**Date:** 2026-12-04 · **Component:** time (the private-scan sweep)

## What was wrong

The body of the pull request that carries `2026-12-04-the-private-scan-sweep-closes-by-the-record.md` still said the
sweep closes seats that herdr reports `done`. That is the behaviour the change removes, and the test it cited as proof
asserts the opposite (*herdr's done alone closes nothing*). With a squash merge the body becomes the commit message.

## The change

The body now says what ships: the sweep matches a seat by its cwd or foreground cwd; a `working` seat holds; a terminal
errand record hands the seat to `bin/seat/seat-reap.sh private-scan`, and the sweep holds if the reaper keeps it;
`needs-decision` and any unfinished record are kept and said so; `done` alone closes nothing; `pgrep` stays the last
word for a seat started outside herdr. The closing line names the tier as T2, because the change adds a gate row, as
`bin/forge/merge-tier.py` prints. No code changed.
