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
