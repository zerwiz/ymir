# A closed seat stops what its worker left running

## What went wrong

seat-reap closed a finished seat's pane and workspace, and nothing stopped what the worker had started: test
daemons, dev servers, replays, browsers and MCP servers kept running, some for days after their terminals were
gone, on a box already under a fork storm.

## What changed

`bin/seat/errand-procs.py list|stop <worktree>`: the processes of the same user whose working directory is the
worktree, that started after the worktree was born (its `.git` entry), and that are not an editor, a terminal or
a file manager. `stop` sends TERM, waits, then KILL. seat-reap's retire and close paths call it right after the
workspace closes, and the count rides the step (`+procs-stopped:<n>`). The box watch reports any orphan whose
terminal session is gone and still burns CPU (`docs/features/the-box-watch.md`).

Not covered: a container a worker raised (the container law labels it), and a process that changed its working
directory out of the worktree.

## Proof

`bin/seat/tests/test_errand_procs.sh` (the test's own sleeps in a temp worktree), gate `errand-procs`. Listed live
against a worker's worktree it named that session's MCP servers and bridges, and not the session's harness.
`test_seat_reap.sh` is 68 ok / 2 fail before and after this change alike (grace cases, not touched here).

## CHANGE LOG

- 2026-12-03 — written with the change.
