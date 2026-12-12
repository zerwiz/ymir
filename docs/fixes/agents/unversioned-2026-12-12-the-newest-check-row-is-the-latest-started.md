## agents · unversioned · 2026-12-12 — the newest check row is the latest STARTED, per workflow and job

### Why

The judge's three items on the first head of #1113 were all true, and two of them were faults in the
rule this change had just written.

1. `completedAt` was the primary key. GitHub stamps a row that is still running
   `completedAt: 0001-01-01T00:00:00Z`, so a **newer** running row sorted *below* an older completed
   green one: the reader would have called a head green while a run it had never seen finish was still
   going, and the door would have merged past it. The mend that hid this class is exactly the class.
2. A check's identity was its `name` alone. Two workflows may carry a same-named job, so one
   workflow's red could hide under another's green. And the `id` tiebreak was dead code: gh's
   `statusCheckRollup` carries no `id`.
3. `bin/forge/INDEX.md` and `bin/agents/INDEX.md` had been derived before #1112 landed, so they would
   have reverted its rows on merge.

### What changed

- `bin/forge/check-rollup.py`: identity is `(workflowName, name)`, or a StatusContext's `context`;
  "newest" is the latest **`startedAt`**; the docstring, the selftest and every claim about `id` are
  gone. A newer red is still never hidden by an older green — the newest row is the verdict.
- `bin/forge/tests/test_check_rollup.sh`: two planted cases added — a running row with the
  `0001-01-01` stamp GitHub really writes, and one job name in two workflows — beside the existing
  red/CLI/both-roads checks. Six checks, all passing.
- `bin/forge/INDEX.md` re-derived from the tree with #1112 merged in. `bin/agents/INDEX.md` carries no
  hunk: `pr-seal.sh` is an existing door the index already lists, and this branch adds nothing there.

### Test

`bash bin/forge/tests/test_check_rollup.sh` — `check-rollup.test: all ok` (six checks).

### Files

- `bin/forge/check-rollup.py`
- `bin/forge/tests/test_check_rollup.sh`
- `bin/forge/INDEX.md`
- `docs/fixes/agents/unversioned-2026-12-12-the-seal-judges-the-newest-check-row.md`
