## forge · unversioned · 2026-12-10 — the base is named, and "landed" is the patch (rework of PR #1021)

The judge refused the first cut of plan 403's door on the plan's own "required before the seal" gaps: it assumed
`origin/main`, a `.yggdrasil/` folder convention, and ancestry as the proof that a branch had landed. This house merges
by squash, so neither door could ever reap a squash-merged branch, and the home contract row the change added was
spliced into another row.

### What changed

- **`bin/forge/landed-lib.sh` (new)** — one answer to "is this branch already in the base?", shared by the reaper and
  the seat's exit. `landed_base <repo> [<branch>]` resolves the base (the repository's own `origin/HEAD`, or the branch
  named) and **never** falls back to `main`/`master`; `landed_in <repo> <base> <ref>` answers by ancestry first and then
  by patch identity (`git cherry` empty), which is what proves a squash- or rebase-merged branch.
- **`bin/forge/reap.sh`** — gains `--base <branch>`; the `main`/`master` fallback is gone and an unresolved `origin/HEAD`
  is refused with the command that sets it. Every judgement (worktrees, local branches, remote branches) uses the shared
  test, so a squash-merged branch is deleted on origin and its worktree removed instead of being kept for ever.
- **`bin/agents/eindri-control.sh`** — `retire_worktree` sources the same library and asks `origin/HEAD` instead of a
  hard-coded `refs/remotes/origin/main`, so the seat's exit and the sweep cannot disagree about a branch.
- **`.agents/home-contract.yaml`** — the reap watch's row is below `config/cron.yaml`'s `why` again, so cron keeps its
  `door`/`required`/`why` and `config/reap-repos.txt` parses `required: false`. The same splice one row above
  (`config/models-allowed.yaml` had lost its `why` to `config/smidja.env`) was repaired with it.
- **Tests** — `tests/test_home_contract_parse.sh` (new): a strict YAML parse that treats a repeated key as a finding,
  plus `home-seed.sh --list` showing both rows as they must read. `tests/test_reap.sh` gains a squash case, a repository
  whose default branch is `preview`, the refusal when `origin/HEAD` is missing, and `--base` accepted/refused.
  `tests/test_eindri_exit_worktree.sh` gains a squash-merged worktree that the seat now removes.
  `tests/reap_fixture.sh` sets `origin/HEAD` and builds the squash-merged branch that the cases rest on.

### Proof

`bash tests/test_home_contract_parse.sh`, `bash tests/test_reap.sh`, `bash tests/test_reap_record.sh`,
`bash tests/test_reap_watch.sh`, `bash tests/test_eindri_exit_worktree.sh` — all pass; `home-contract-check` clean (76
rows); `bin/gates/guards.sh --base origin/main` green (one inherited finding on main); `bin/gates/help-line.py --check`
clean; `bin/gates/inventory.sh --check` clean.

### Known limit

`git cherry` compares patch-ids one commit at a time. A one-commit branch squashed onto the base is proven landed; a
branch of many commits folded into one commit is not, and is left and shown as not landed. The library says so too.
