# Agents: the claim doors have a timeout and a message, and the list reads once (P-0107, P-0158)

**2026-12-15 — plan 448 / P-0107, P-0158.** A `claim.sh release` took 4 min 10 s and `show` timed out at 60 s;
`claim-guard` took 230–243 s of two pushes. A slow home looked like a hung door, and `claim.sh list --all` forked a
subshell per field per claim.

### What changed

- `bin/agents/claim.sh` bounds every call into the home door with `CLAIM_TIMEOUT` (default 30 s): over it the message
  names the wait (`home-sync begin` or `home-sync ship`) and the local copy is used; `check --sync` exits 2 rather than
  guess. `now`/`epoch`/`f_get` use bash builtins for the ledger's ISO timestamps, and `list` prints in one Python pass
  (26→26 forks at N=4/40 instead of 81→297).
- `bin/gates/guards/claim-guard.sh` bounds `claim.sh check` with `CLAIM_GUARD_TIMEOUT` (default 30 s), says
  "timed out ... waiting for the claims ledger ... failing open", and syncs the home only once per push.
- `bin/agents/tests/test_claim_timeout.sh` (gate `9382-claim-doors-timeout.sh`) proves both timeouts and the message;
  the `claim-list` row of `config/fork-budget.yaml` proves the list stays flat.

### Test

`bash bin/agents/tests/test_claim_timeout.sh`; `bash tests/test_claims_ledger.sh` (31 passed); `bash
bin/gates/forkcount.sh --row claim-list` PASS.

### Files

`bin/agents/claim.sh`, `bin/gates/guards/claim-guard.sh`, `bin/agents/tests/test_claim_timeout.sh`,
`bin/gates/checks.d/9382-claim-doors-timeout.sh`, `bin/gates/tests/forkcount/fixtures/claim_list.sh`
