## forge · unversioned · 2026-12-10 — branches and worktrees are reaped, and a retired branch leaves a record

One repository had grown to hundreds of local and remote branches and dozens of worktrees. Every errand cuts a branch
and a worktree, closing a seat removed neither, and a sweep could not tell a husk from the only copy of some work.

### What changed

- `bin/forge/reap.sh` (new) — dry run by default. Removes merged clean worktrees, deletes merged and duplicated local
  branches, records every branch with no full copy on origin before deleting it (and refuses the run when it cannot),
  and deletes merged remote branches.
- `bin/agents/eindri-control.sh exit` — removes the errand's worktree when it is merged and clean; otherwise keeps it
  and names the branch, commit and reason in the exit line. `.pi/extensions/eindri.ts` now shows that line.
- `bin/time/nornir-job-reap-watch.sh` (new) and a row in `config/cron.yaml.example` — one wake when a repository holds
  over 20 worktrees or 100 branches. It only reports.
- `bin/gates/checks.d/9270-reap-records-first.sh` (new) — fails when a local-only branch is deleted before its record
  row is on disk.

### Proof

`bash tests/test_reap.sh`, `bash tests/test_reap_record.sh` (passes for the real door, and refuses a copy with the
record step cut out), `bash tests/test_reap_watch.sh`, `bash tests/test_eindri_exit_worktree.sh`.

### Known limit

Merged means ancestor of `origin/main`. A squash-merged branch does not pass, so it is left on origin.

### Rework 2026-12-10 — the limit above is closed: the base is named, and landed means the patch is in it

The judge refused the first cut on the plan's own "required before the seal" gaps (plan 403 §6). All of them are now
built, and the `Known limit` above no longer holds:

- **`--base <branch>`** (`bin/forge/reap.sh`) — everything is judged against one base, named on the command line or
  defaulting to the repository's own `origin/HEAD`. The `main`/`master` fallback is gone: a repository whose default is
  `preview` is read as preview, and one whose `origin/HEAD` cannot be resolved is refused and named, with the door that
  sets it (`git -C <repo> remote set-head origin -a`). Proved on a throwaway repository whose default is `preview`
  (`tests/reap_fixture.sh` `make_preview_repo`), and on the refusal when `origin/HEAD` is deleted.
- **Landed means the base holds every patch** — ancestry first, then `git cherry <base> <ref>` empty
  (`bin/forge/landed-lib.sh`). A branch merged by **squash** keeps a different SHA and the same patch, so it is now
  deleted on origin and its worktree removed instead of being kept for ever. Its honest limit is written in the library:
  a one-commit branch squashed onto the base is proven landed; a many-commit branch folded into one commit is not.
- **`bin/agents/eindri-control.sh exit`** sources the same library, so the seat's exit and the sweep can never disagree
  about a branch again; it no longer names `refs/remotes/origin/main`.
- **`.agents/home-contract.yaml`** — the reap watch's row was spliced into the `config/cron.yaml` row (cron lost its
  `door`/`required`/`why`, and both rows carried duplicate keys). Both rows are whole and ordered, and the same splice
  one row above it (`config/models-allowed.yaml` had lost its `why` to `config/smidja.env`) was repaired with them.
  `tests/test_home_contract_parse.sh` proves it: a strict YAML parse with a repeated key as a finding, and
  `home-seed.sh --list` showing cron `required: true` and reap-repos `required: false`.
