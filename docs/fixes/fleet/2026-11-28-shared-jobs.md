# Shared jobs: pieces in the claims ledger, done only when the receiver checked the artifact

Date: 2026-11-28 · Component: fleet (shared work) · Plan 386

## What was wrong

A job spanning machines was stitched together by hand: split files, loops, a pull on a timer. A push that failed
was silent, a reported commit that was not the work was accepted until someone looked, and no one place showed the
whole job.

## What changed

- No new store. `bin/agents/claim.sh` gained the key `job:<id>.<piece>`, the verbs `open`, `set` and `finish`, the
  state `done` (never taken again), and job fields a piece keeps through every rewrite.
- `bin/fleet/job.sh` is the door: `new`, `split` (by weight, re-run to re-balance), `next`, `claim`, `report`,
  `done`, `stalls`, `show`.
- `done` checks the artifact on the machine that runs it: `file:`, `marker:` or `commit:` (fetched, on the branch,
  and not older than the job). A file made on one machine and needed on another is accepted only from the receiver.
- `stalls --tell` sends each stuck piece once, through `fleet-tell`, to its holder, the seats waiting and the owner.
  A tell that fails is not marked as told.
- `bin/fleet/machine-record.sh` measures what a machine can run (roles, GPUs, harnesses, models, free disk) and
  `fit` names the machines that meet a job's needs. What cannot be read is listed as unread.

Proof: `bash bin/fleet/tests/test_job.sh` and `bash tests/test_claims_ledger.sh`.

## CHANGE LOG

- 2026-11-28 — opened with plan 386.
