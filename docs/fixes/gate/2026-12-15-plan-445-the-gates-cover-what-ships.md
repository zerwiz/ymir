## gate · 2026-12-15 — the gates cover what ships, and a slow gate is named (plan 445)

### Why
A test a PR added could run in no gate (P-0131), the whole-tree gate runs close to its timeout
(P-0130), and a test could run the real `eindri-start.sh` and seat a real worker (P-0114).

### Files
- `bin/gates/tests/test_every_test_runs.sh` and `bin/gates/tests/test_every_test_runs_selftest.sh`
- `bin/gates/tests/ungated-tests.txt` (the frozen legacy list; it may only shrink)
- `bin/gates/timing.sh`, `bin/gates/ci-verify.sh`, `.github/workflows/ymir-gates.yml`
- `bin/gates/tests/test_gate_timing.sh`
- `bin/gates/checks.d/9366-every-test-runs.sh`, `9381-gate-timing.sh`

### What
- **Every live `test_*.sh` / `*.test.*` belongs to exactly one gate.** The meta-test reads every
  gate under `bin/gates/checks.d/` (and the check scripts in `bin/gates/checks/` they call),
  refuses a test owned by two gates, and refuses an unlisted test. Tests that predate plan 445
  sit in `bin/gates/tests/ungated-tests.txt`; the list may only shrink and a line added to it is
  refused against `origin/main`. The selftest proves each refusal.
- **Gate time is budgeted.** `ci-verify.sh` writes one `name<TAB>ms` line per gate to the timing
  file. `bin/gates/timing.sh` reads it against the 2700 s whole-tree limit (70% line = 1890 s),
  names a slow gate, and files one deduplicated P-row through `bin/records/problem.sh`. On a
  main push the workflow also syncs one `gate-budget` issue; the heart's `issue-watch` turns it
  into a P-row and resolves it when the issue closes.

### Verified
```bash
bash bin/gates/tests/test_every_test_runs.sh              # every live test owned once or legacy
bash bin/gates/tests/test_every_test_runs_selftest.sh     # unlisted / twice-owned / grown legacy refused
bash bin/gates/tests/test_gate_timing.sh                  # 8 passed: threshold, check, P-row once
```

## CHANGE LOG

- **2026-12-15** — sindri (errand fix-plan-445): written with the gate coverage and timing budget. Source: plan 445 items 1 and 4; P-0130, P-0131.
