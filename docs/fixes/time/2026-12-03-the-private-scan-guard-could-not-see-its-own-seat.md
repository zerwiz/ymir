# The private-scan guard could not see its own seat

**Date:** 2026-12-03 · **Component:** time (the private-scan sweep)

## What was wrong

The twice-daily sweep (`config/cron.yaml`: `@heart 06:10` and `18:10` →
`bin/time/nornir-job-private-scan.sh`) is meant to seat one triage errand at a time. Before seating, it asked
whether one already lived:

    pgrep -f "yggdrasil/private-scan"

That asks the **command line**. A pi seat's worktree is its **working directory**, so an idle seat's command line
carries no such path. The guard therefore never saw the seats the job had raised itself, decided nobody was
triaging, and seated another — and because the seat was spawned with `--force`, the spawner's own duplicate guard
was skipped too. Nothing closed the finished seat either.

## How it was measured

On 2026-12-03 the machine carried **seven idle `private-scan` shells**, dated 19, 20, 21, 22, 24 November and two
more, from twelve sweeps — one pane nearly per sweep, on a box with 11 GB of memory. Thirteen agent panes were open
in total where one was working.

## The change

`seat_lives()` replaces the bare `pgrep`:

- it asks `herdr agent list` for seats whose **cwd** is the private-scan worktree, which is where a seat actually lives;
- it **closes** any seat reporting `done` — a finished triage holds no work, and that is why the shells accumulated;
- it holds the sweep only for a **living** seat;
- the old `pgrep` stays as the last word for a seat started outside herdr.

Three tests in `bin/time/tests/test_private_scan_exit.sh` prove it bites: a living seat stops a second errand and
raises nothing; a finished seat is closed rather than counted, and the fresh errand is raised; a seat in another
worktree holds nothing here.

## What it does not do

It does not close the panes that already exist. Those were closed by hand on 2026-12-03 (seven panes, thirteen to
two). It does not change the schedule, the brief, or what the errand does with a finding.
