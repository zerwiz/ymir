# Fleet: the fleet in one read, and a tick that keeps records and stalls current

**Plan 386, phase 4. Built 2026-12-03.**

## Why

The machine records (phase 1) and shared jobs (phases 2 and 3) existed, but only by hand. Nothing re-measured a
machine, and nothing said a stalled piece unless someone ran `job.sh stalls --tell`. "What is the fleet doing?" took
four commands.

## What changed

- `bin/fleet/fleet-view.sh` (new): machines, this machine's workers, shared jobs and what is stuck, in one read, with
  `--json`. Each part comes from the door that owns it. A door that does not answer is shown as `unread: …`, never
  dropped.
- `bin/time/nornir-job-fleet-jobs.sh` (new): runs `machine-record.sh write` and `job.sh stalls --tell`. If one half
  fails it is named, and the other half still runs.
- `config/cron.yaml.example`: `@every:15 bin/time/nornir-job-fleet-jobs.sh`, on any role.

## Tests

`bin/fleet/tests/test_fleet_view.sh` (new): the four sections are always present, worker rows are listed, a missing
herdr is shown as unread, `--json` has the four parts, and usage exits 2.

## Waits

The row goes into each home's `config/cron.yaml`. Machine records are shared between machines (the home ignores
`state/fleet/`, §8 question). Other machines' workers in the view need plan 384's report to the heart. The next
Kvöldvaka episode runs on the job tool.
