# The private-scan guard could not see its own seat

**Date:** 2026-12-03 · **Component:** time (the private-scan sweep)

## What was wrong

The twice-daily sweep (the home's `$YMIR_HOME/config/cron.yaml`: `@heart 06:10` and `@heart 18:10` →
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

- it asks the one reader of herdr, `bin/seat/herdr-agents.py`, for seats whose **foreground cwd or cwd** is the
  private-scan worktree — a seat that cd's inside its worktree is still seen;
- a seat reporting `working` holds the sweep;
- otherwise the **errand's record** (`state/private-scan.status`, last line) decides, never herdr's `agent_status`
  alone — herdr's `done` means the agent ended its turn, not its work (the judge measured a live pi reporting `done`;
  `herdr-agents.py` counts `done` as live):
  - a terminal record (`done|failed|accepted|returned|closed`) hands the seat to `bin/seat/seat-reap.sh private-scan`,
    the house's one closer; if the reaper keeps it (its idle grace), the sweep still holds;
  - `needs-decision` is kept — it waits for the Allfather (the 2026-11-18 errand stopped exactly there);
  - any other record is kept;
- every close and every keep is printed, never sent to `/dev/null`;
- the old `pgrep` stays as the last word for a seat started outside herdr.

Nine tests in `bin/time/tests/test_private_scan_exit.sh` §7 prove the rule: a working seat holds and is never handed
to the reaper; `done` with a `needs-decision` record is kept and said so; `done` with a `working` record closes
nothing; a terminal record hands the seat to seat-reap, the sweep closes no pane itself, prints what was closed and
raises the fresh errand; a seat the reaper keeps still holds; a seat matched by its foreground cwd holds; a seat in
another worktree holds nothing. Against the previous `seat_lives()` nine of the 26 assertions turn red.

## What it does not do

It does not close the panes that already exist. Those were closed by hand on 2026-12-03 (seven panes, thirteen to
two). It does not change the schedule, the brief, or what the errand does with a finding.
