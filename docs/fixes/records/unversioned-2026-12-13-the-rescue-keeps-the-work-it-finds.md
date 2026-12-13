## records · unversioned · 2026-12-13 — the rescue keeps the work it finds: the registered remote, no committed secret, no lost worktree

### Why
The judge's second round on PR 1148 (head `008d78c5`) reproduced three faults with probes. The rescue pushed a copy's
work to the alphabetically first remote — `fork`, not the registered `origin` — and carried a committed `.env` holding a
`ghp_` token with it. `remove_copy()` rmtree'd a repository whose linked worktree lived outside it, so that worktree's
detached commit was lost: the ledger's own clean-up destroyed work. And a Linux-only `ionice` was called unguarded on
every seat, so a macOS seat's scan died with 127 and looked like `no-ledger-scan`. The suite that would have caught any
of it ran in no gate.

### What
- `push_remote()` chooses the remote whose URL matches a registered slug of the project (`Registry.slugs`), preferring
  `origin` when several do. No registered match means no push at all: the copy is kept and the reason is named, because
  a fork is never pushed to. The cleanup PR's slug comes from that same remote.
- `push_scan()` / `commit_offenders()` read every commit a push would carry (`rev-list <ref> --not --remotes`) and
  judge each changed file by `secret_name()`, `SECRET_TEXT` and `RESCUE_MAX_BYTES`, refusing the whole push on a hit.
  Both pushes run it: the rescue commit and the other-local-branches loop. Past `PUSH_SCAN_MAX_COMMITS` (500) commits it
  refuses and asks a person rather than push what it did not read.
- `linked_worktrees()` reads `git worktree list --porcelain`. `inspect()` counts a copy's linked worktrees' detached
  HEADs as its unpushed work (so the copy is never judged safe to delete) and records them in `worktrees`. Both rmtree
  roads — `remove_copy()` and `archive_copy()` — keep the copy while anything hangs on it (`keep_worktrees()`).
- `REMOTE_CMD` and the daily round's `low()` prefer the seat's `bin/agents/build-nice.sh`, then guard `ionice` with
  `command -v`, then run under `nice` alone (RULES/05: a GNU-only caller may fall, never rise).
- `config/projects.schema.json`: `$defs.copy.worktrees`.
- `tests/test_project_ledger.sh`: fourteen new cases — a copy with a `fork` remote that sorts before the registered
  `origin`, a committed `.env` holding a `ghp_` token, a repository whose linked worktree lives outside it with a
  detached commit, and `ionice` absent from PATH on both roads.
- `bin/gates/checks.d/0558-project-ledger.sh` (new): the suite now runs in CI. Before this it ran nowhere.

### Files
- `bin/records/project_copies.py`
- `bin/time/nornir-job-project-ledger.sh`
- `config/projects.schema.json`
- `bin/gates/checks.d/0558-project-ledger.sh`
- `tests/test_project_ledger.sh`
- `docs/fixes/records/unversioned-2026-12-13-the-rescue-keeps-the-work-it-finds.md`

### Verified
`bash tests/test_project_ledger.sh` — 76 passed, 0 failed. The same suite run against the judged head `008d78c5`:
12 failed, reproducing all three probes (the fork took the branch, the token reached the remote, and the outside
worktree's commit was gone). `bash bin/gates/checks.d/0558-project-ledger.sh`: the gate row passes.
`bash bin/gates/guards.sh --base origin/main`: clean.

## CHANGE LOG

- **2026-12-13** — opened, with the fix it records.
