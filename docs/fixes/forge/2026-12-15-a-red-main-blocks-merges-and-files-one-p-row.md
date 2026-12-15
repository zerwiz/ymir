## forge · 2026-12-15 — a red main blocks merges and files one P-row (plan 445 item 2)

### Why
Main was tested only when a PR ran; a red main issue was opened but no P-row carried it and no
merge door refused while it stood, so Garmr's six failures sat on main.

### Files
- `bin/agents/pr-seal.sh`
- `bin/forge/issue-prow.sh`, `bin/forge/issue-watch.sh`
- `bin/agents/tests/test_pr_seal_operator.sh`, `bin/agents/tests/test_pr_seal_own.sh`
- `bin/gates/tests/test_main_red_prow.sh`
- `bin/gates/checks.d/0140-main-red.sh`

### What
- **Merges are blocked while main is red.** `pr-seal.sh` refuses on every road (seat, judge,
  author, operator) while an open `main-red` issue stands, naming the issue.
- **The issue becomes one P-row.** `issue-prow.sh` files a P-row through `bin/records/problem.sh`
  keyed by the issue number (deduplicated), and moves it fixed when the issue closes. It handles
  both `main-red` and `gate-budget`. The heart's `issue-watch.sh` calls it when it sees either
  issue, and the workflow's main-push `main-red` and `gate-budget` issues are the triggers.

### Verified
```bash
bash bin/agents/tests/test_pr_seal_operator.sh   # 17 passed, includes red main blocks
bash bin/agents/tests/test_pr_seal_own.sh         # 33 passed, includes red main blocks
bash bin/gates/tests/test_main_red_prow.sh        # 6 passed
```

## CHANGE LOG

- **2026-12-15** — sindri (errand fix-plan-445): the main-red merge block and the issue P-row door. Source: plan 445 item 2; P-0164.
