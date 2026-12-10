# Shared jobs: one job on several machines

## What it is

A job is a list of pieces. Each piece says what it must leave behind: a file, a line in a log, or a commit. One
machine can make pieces while another uses them, or a list can be divided between machines. A piece counts as done
only when the machine that needs it has checked that the result is there.

## What you need

- A home shared by git between the machines (the pieces travel in `state/claims/`).
- `fleet-tell` set up, if stalls should reach other machines.
- This row in your home's `config/cron.yaml`, so every machine re-measures itself and says each stalled piece once:

  ```text
  @every:15 bin/time/nornir-job-fleet-jobs.sh
  ```

## The commands

```sh
bin/fleet/job.sh new episode --owner host-a --pace 600 \
  --piece "stills=file:~/work/stills/01.png" \
  --piece "clip=file:~/work/clips/01.mp4" --after clip=stills
bin/fleet/job.sh split episode --seat host-a=2 --seat host-b=1   # run again to re-balance
bin/fleet/job.sh next episode                                    # what this machine can start now
bin/fleet/job.sh claim episode                                   # take the next ready piece
bin/fleet/job.sh report episode stills --at ~/work/stills/01.png # the maker says where it is
bin/fleet/job.sh done episode stills                             # the receiver checks it
bin/fleet/job.sh stalls --tell                                   # what is stuck, told once
bin/fleet/job.sh show                                            # every job and piece
```

Which machine can run a piece:

```sh
bin/fleet/machine-record.sh write                         # measure this machine
bin/fleet/machine-record.sh fit vram=8000 harness=pi      # the machines that meet the needs
```

The whole fleet in one read — the machines, the workers on this machine, the shared jobs and what is stuck:

```sh
bin/fleet/fleet-view.sh          # machines · workers on this machine · shared jobs · what is stuck
bin/fleet/fleet-view.sh --json
```

## Limits

- Nothing moves files between machines. You, or a sync you already run, put the result where the receiver looks.
- Nothing runs `done` for you. `write` and `stalls` run every 15 minutes if your schedule carries the
  `nornir-job-fleet-jobs.sh` row in *What you need* (see [the fleet registry](the-fleet-registry.md)).
- A machine record stays on the machine that wrote it unless your home shares `state/fleet/`.
- A stall is judged by the pace you gave, else by the job's own finished pieces, else one hour.
- Names of jobs and pieces use letters, digits, `-` and `_`.

## If it does not work

- `NOT shared`: the home could not be pushed. Fix the home, then run the command again.
- `the receiver runs job.sh done`: run `done` on the machine that needs the piece.
- `older than the job`: the commit named is not this piece's work. Push the new commit and report it.
- A held piece whose worker died: `bin/agents/claim.sh take job:<id>.<piece> --errand <id> --adopt-stale`.

## CHANGE LOG

- 2026-11-28 — opened with plan 386.
- 2026-12-10 — *Limits*: said which commands run on a timer. Was: nothing runs them.
- 2026-12-10 — folded the appended 2026-12-03 section (plan 386, phase 4) into the body: `fleet-view.sh` into *The
  commands*, the cron row into *What you need*. The CHANGE LOG is the last section again, per RULES/06 §1. Source: the
  rework of PR #1025.
