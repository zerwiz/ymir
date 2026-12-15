## gate · unversioned · 2026-12-15 — batched delivery: PR in the gathered repository, urgent fixes carried, desk asked, redaction, cleanup

### Why
The judge asked for six mends on pull request 1289: a borrowed `pr-open.sh` opened the PR from the house checkout; a second urgent fix rolled the first one off the machines; `activate` ignored a call on the desk; several secret shapes reached the logs; the `gather.sh` changes had no test; packed bundles and urgent worktrees were never removed.

### Files
- `bin/forge/pr-open.sh` · `bin/forge/gather.sh` · `bin/forge/batch_delivery.py`
- `config/batch-delivery.json.example`
- `.agents/tests/batch-delivery.test.sh` · `.agents/tests/gather.test.sh`
- `docs/features/batched-delivery.md`

### What
`pr-open.sh` takes `PR_OPEN_DIR`, and `gather.sh` sets it, so a repository with no forge scripts gets its PR in itself. An installed urgent fix is held on `urgent/<errand>` and built into every later urgent batch until it is in the base. Each `activate` first asks that machine's desk; a held desk waits without a new trial. Redaction covers header schemes, keyword names and bare key shapes, and runs before any cut. The packed bundle and finished or replaced urgent batches are removed.

### Verified
Both test files pass, and their new cases fail on the judged head `9f74ba033a41`. Machines, apps, desks and `gh` are stand-ins. No real machine, call or pull request was exercised.
