## gates · unversioned · 2026-12-15 — the worker-checkout test passes inside a seat

`bin/gates/tests/test_worker_main_checkout.sh` made its scratch folder with a bare `mktemp -d`. In a worker seat
`TMPDIR` lies under `…/ymir/seats/`, so the "plain override" case passed a seat path, the guard refused it as a worker,
and the gate failed in every seat (the judge of #1210).

### What changed

- The scratch folder is made under `/tmp`, never under the caller's `TMPDIR`.

Test: the same file, run with `TMPDIR` set under `…/ymir/seats/s1/tmp`: FAIL before, PASS after; PASS without it.
