## time · unversioned · 2026-12-15 — the NSR compliance job test keeps the Runes lock in its temp home

`bin/time/tests/test_nsr_compliance_job.sh` ran the job with `YMIR_HOME`/`YMIR_STATE_DIR` but not `BROKK_HOME`, so `runes-append.sh` took its default lock path at `<repo>/state` and created a real tree `state/` during the gate — which the later compliance check correctly refused.

### What changed

- The test sets `BROKK_HOME` and `HOME` to its temp home and creates the fixture state/config shelves.

Test: run with a clean `HOME`: exit 0 and no `state/` in the tree.
