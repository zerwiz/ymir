## gates · unversioned · 2026-12-15 — the gate tests are hermetic on a clean runner

Three gate tests depended on the developer box and went red on the CI runner:

- `bin/gates/tests/test_opencode_launcher.sh`: door 4 now puts an `opencode` stub on `PATH` (CI has none) and makes its request unique per run so a repeated local run does not collide on the derived branch.
- `bin/gates/tests/test_hooks_seated.sh`: the unseated-gates case now uses a fresh checkout with its own unseated `.githooks`, instead of a repo already seated by the earlier case.
- `bin/time/tests/test_nsr_compliance_job.sh`: the test sets `BROKK_HOME` and `HOME` to its temp home, so the Runes lock lands in the fixture and no `state/` appears in the tree (which had tripped the compliance state check).

### What changed

- Test stubs and fixtures only; no runtime behaviour changed.

Test: each file run under `env -i PATH="$PATH" HOME=/tmp/cihome TERM=dumb bash <file>` passes; `state/` is absent after the NSR job test.
