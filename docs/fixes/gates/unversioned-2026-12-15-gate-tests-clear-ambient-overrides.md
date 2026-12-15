## gates · unversioned · 2026-12-15 — the gate tests clear ambient seat overrides

The test fixtures ran under the seat's `BROKK_ROOT_OVERRIDE` and related overrides, so `bin/time/tests/test_nsr_compliance_job.sh` ran the NSR gates from another tree and failed on a seat. The gate tests now unset the seat override variables before building their own fixtures.

### What changed

- `bin/time/tests/test_nsr_compliance_job.sh`, `bin/gates/tests/test_opencode_launcher.sh`, `bin/gates/tests/test_hooks_seated.sh`, `.agents/tests/garmr.test.sh`, and `bin/vault/tests/test_home_write_guard.sh` clear ambient seat overrides.

Test: each file passes with the seat's overrides set and with a clean `HOME`; no `state/` is created in the tree.
