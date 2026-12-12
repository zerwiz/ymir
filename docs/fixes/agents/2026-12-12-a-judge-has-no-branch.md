# agents · 2026-12-12 — a judge has no branch, and is not false-done for it

## What went wrong

`verify_record` in `src/ymir_runtime/watch.py` read every finished errand's record as a commit built on a branch.
A review or scout errand (`kind=scout` in its `.meta`) commits nothing: the sha in its record is the head it judged.
So every judge that finished was marked `false-done` (`commit <sha> on detached, a branch … does not have`). Its
closure then read unproven and the liveness sweep marked it failed: three false wakes per judge.

## What changed

For `kind=scout`, `verify_record` checks only that the named sha exists in the named repo, on the named machine.
A sha the repo does not hold is still a fault, and a machine that does not answer still gives no verdict. Every other
errand is checked as before.

## Proof

`python3 -m unittest ymir_runtime.tests.test_watch` (from `src/`). Three new cases: a judged head passes; an invented
sha is false-done; a ship errand on a detached head is still false-done.

## CHANGE LOG

- 2026-12-12 — an Eindri (errand sindri-a-judge-is-called-false): written with the change.
