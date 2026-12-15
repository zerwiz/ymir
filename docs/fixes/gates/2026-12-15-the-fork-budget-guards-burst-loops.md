# Gates: the fork budget guards burst loops at the tool (plan 448)

**2026-12-15 — plan 448, the class guard.** A tool that reads a list forks per item unless something measures its
process count before it ships. `bin/gates/forkcount.sh` is that measurement, and `config/fork-budget.yaml` is the list
of hot-path tools it holds to a flat process count.

### What changed

- `bin/gates/forkcount.sh` runs each configured tool over a fixture of N items and 10N items under
  `strace -f` (clone/clone3/fork/vfork), failing when the count grows beyond the row's slack or the 10N run exceeds its
  budget. `--row`, `--list`, `--config` and `--check` (default) are its verbs.
- `config/fork-budget.yaml` names the hot paths: `capabilities.sh`, `secret-guard.sh --all`, `config-scan.py`,
  `skill-index-scan.py`, `claim.sh list --all` and the home door's `begin`/`sync`.
- `bin/gates/checks.d/9354-fork-budget.sh` runs the proof in CI; `bin/gates/tests/test_fork_budget.sh` proves a
  per-item loop is refused for growing with N, a one-pass reader passes, and every row over budget fails.

### Test

`bash bin/gates/tests/test_fork_budget.sh` — all rows flat; a planted per-item loop (`bash -c 'for f ...; do /bin/true;
done'`) fails with "forks grew with N". `bash bin/gates/forkcount.sh` on the real tree: capabilities 11→11 forks,
secret-guard 10→10, config-scan 1→1, skill-index-scan 0→0, claim-list 26→26, home-door-begin 17→17.

### Files

`bin/gates/forkcount.sh`, `.agents/config/fork-budget.yaml`, `bin/gates/tests/test_fork_budget.sh`,
`bin/gates/tests/forkcount/`, `bin/gates/checks.d/9354-fork-budget.sh`
