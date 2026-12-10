## forge · unversioned · 2026-12-10 — long-lived branches are kept, and the suite proves §6.2 (rework of PR #1021)

The judge found two things on the second cut of plan 403's door: the sweep deleted every remote branch whose tip is
reachable from the base — which is exactly where a long-lived branch lives — and the proof plan 403 §6.2 asks for (a
worktree outside `.yggdrasil/`) was answered by the code but never by the suite.

### What changed

- **`bin/forge/reap.sh` — the keep list (plan 403 §6.4).** A long-lived branch is never swept, however merged it
  looks. `develop`, `staging`, `preview` and `release/*` are kept with no configuration at all; `--keep <branch|glob>`
  adds one for a run (repeatable), and `$YMIR_HOME/config/reap-keep.txt` adds them per repository, one line as
  `<repo name or *> <branch or glob>`. **Both sweeps honour it** — the local branch and the remote one — so a
  `develop` sitting at the base's own tip survives `--apply` on origin as well as here, and the dry-run table shows it
  as `keep` with the reason `long-lived: the keep list names it` instead of leaving it out of the answer. A keep line
  that is not `<repo|*> <pattern>` is named in the output and ignored; a keep file that exists and cannot be read
  refuses the run, because a list that silently stopped protecting is worse than no list.
- **`.agents/config/reap-keep.txt.example` (new) + a `config/reap-keep.txt` row in `.agents/home-contract.yaml`** —
  the shape a home receives, and the contract row that makes it reachable in every install.
- **`tests/reap_fixture.sh`** — one of every worktree the door must judge: a merged clean one **outside** `.yggdrasil/`
  (`$T/elsewhere`, plan 403 §6.2), a **locked** one that is merged and clean, a **detached** one on the base, and a
  `develop` at the base's tip pushed to origin.
- **`tests/test_reap.sh`** — the proof the judge asked for: the outside worktree is listed for removal and is removed
  by `--apply`; the locked worktree and its merged branch stay, and so does the detached one; `develop` is shown as
  keep on both sweeps and survives `--apply` locally and on origin; `--keep` protects a branch; a pattern scoped to a
  repository in the home's list protects only that repository; and a malformed keep line is named, not guessed.
- **`tests/test_reap_watch.sh`** — the fixture now holds six worktrees, so the wake's count is asserted as six.
- **`tests/test_home_contract_parse.sh`** — the keep list's contract row is held to the same bar as the two rows the
  first rework repaired: `defaulted`, `door: "-"`, not required, with a `why`, and the seeder reads it that way.
- **`docs/features/reap-branches-and-worktrees.md`** — the `--keep` command, the two `Long-lived` rows in the table,
  the keep-list section, the refusal line and the limit it leaves.

### Proof

`bash tests/test_reap.sh`, `bash tests/test_reap_record.sh`, `bash tests/test_reap_watch.sh`,
`bash tests/test_home_contract_parse.sh`, `bash tests/test_eindri_exit_worktree.sh` — all pass;
`bin/gates/checks/home-contract-check.sh` clean (77 rows).

### Why it was wrong before

The sweep's only question about a remote branch was "is it merged into the base?", so `origin/develop` and
`origin/staging` at `main`'s tip were deleted on the first `--apply` (probed by forseti, `failed=0`). A branch being
reachable from the base says it is finished *as work*; it says nothing about whether the branch is long-lived — and
`develop` is the one branch a repository keeps for years at exactly that commit.
