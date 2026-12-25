# Gates: the fork budget says when it measured nothing, and covers claim-guard (plan 448)

**2026-12-25 — plan 448, the finish.** The plan's four parts were already on main (the fork budget, the flat door
reads, the claim timeouts, the ssh scope; see the 2026-12-15 notes in `gates/`, `home/`, `agents/`, `seat/`). Building
the rest found two holes in the guard itself.

### What was wrong

- `forkcount.sh` needs `strace`. Where it is absent (heimdall had none) every row printed `SKIP` and the gate exited 0,
  so a green check measured nothing and nobody was told. Three of `test_fork_budget.sh`'s cases (a per-item loop is
  refused, a one-pass reader passes, a row over budget is refused) then failed on that machine, because they read the
  silent pass as a result.
- The 2026-12-15 note names a `--check` verb that the script did not have.
- P-0158's `claim-guard` had no budget row, so its process count could grow with the ledger and nothing would say so.

### What changed

- `forkcount.sh` ends with a `NOT MEASURED on this machine: <rows>` line when any row was skipped, and
  `--require` (or `FORKCOUNT_REQUIRE=1`) turns that into exit 3. A seat that proves a candidate (RULES/59) sets it.
  `--check` is accepted as the default verb. `FORKCOUNT_STRACE=<path>` names the strace, so a test can prove the
  missing case.
- `config/fork-budget.yaml` (`.agents/config/`) gains a `claim-guard` row: one push against a ledger of N
  and 10N claims (`bin/gates/tests/forkcount/claim_guard_probe.sh`). The guard asks the ledger about the pushed branch
  only, so the count must stay flat.
- `test_fork_budget.sh` names the three measuring cases as skips without strace, and gains three cases that need no
  strace: an unmeasurable row is a `SKIP` that says NOT MEASURED, `--require` exits 3, and so does the env switch.

### Not changed, on purpose

`claim-guard` asks `claim.sh check` once per pushed branch, so a push of many branches forks per branch. A push is
human-sized, and the 230-second cost of P-0158 was the ledger wait, which the timeout already caps. The row measures
growth with the ledger, which is what could silently return.

### Test

`bash bin/gates/tests/test_fork_budget.sh` passes on a machine without strace (three named skips) and measures all
rows on one with it. On a measuring machine, `bin/gates/forkcount.sh --require` must exit 0.

### Files

`bin/gates/forkcount.sh`, `.agents/config/fork-budget.yaml`,
`bin/gates/tests/test_fork_budget.sh`, `bin/gates/tests/forkcount/claim_guard_probe.sh`
