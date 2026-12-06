# The liveness sweep judges live seats only

**Date:** 2026-12-05 · **Component:** agents · **Serves:** plan 275, P3 (a birth rate above the ceiling is a defect; the
churn fix reduces forks), raised by the box-watch process-storm alert

## What was wrong

`bin/agents/eindri-liveness.sh sweep`, run by the arm watcher, walked every errand record the arm had ever written (410
here) and judged each one, the 409 closed ones included. Each judgement forked about ten processes (`tail`, `sed`, command
substitutions), so one pass cost about 4,000 forks and the process-storm ward raised an hourly alert at about 2,000 new
processes a second.

## The change

- The sweep reads each record's last status line with bash alone (no fork) and leaves out a record that is closed
  (`done`, `failed`, `needs-decision`, `paused`: exactly the words `judge()` on main already skips) or that has no status
  line. No record main would have judged is newly left out: an `unproven` record (an act that ended without its proof)
  is still judged, and the test proves it. The header says how many it left alone, so the narrowness is visible. Naming
  an id on the command line still judges it.
- `eindri-liveness.sh archive [--days N] [--dry-run] [--restore <id>]` moves the files of closed records older than N days
  (default 14) to `state/archive/eindri/`. Nothing is deleted, `--restore` brings one back, and a live record never moves, and neither does one marked
  `needs-decision` or `paused`. `--days` or `--restore` given with no value exits 2 at once; before the review it left
  `shift 2` failing at one argument and spun forever.

## Measured

On this machine, 410 records, `check`, counted from `/proc/stat` processes: **4,027 forks before, 29 after**; the wall
time fell from about 2 s to well under one. `--dry-run` named 223 closed records older than 14 days.

## Proof

`bash bin/agents/tests/test_liveness_sweep_closed.sh` — 303 records, one live: only that one is judged and found DEAD, the
header counts 302 left alone, a pass forks under 600, an old closed record archives, a fresh one stays, an old live one
never moves, `--restore` returns one, an `unproven` seat is still judged, and `archive --days` / `archive --restore`
with no value exit 2 inside a 5 s timeout (the head before the review hung: rc 124).
