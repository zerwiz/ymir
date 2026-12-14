## records · unversioned · 2026-12-14 — the rescue never stages the whole working tree

### Why
The judge of #1148 (round 5) found a fault from `590c98c80`. The rescue built a temp-index commit whenever a copy
had unpushed commits, even when no files were to be taken. `git add -A --` with no paths stages the WHOLE working
tree, so every held-back file went into the commit:
- an untracked file, when the remote is not known to be private;
- a secret-shaped file;
- a file over 5 MB.

The judge proved it with a public project: one unpushed commit plus `untracked.txt` pushed `untracked.txt` to
`cleanup/<date>`. On a private remote, a held-back `.env` made `push_scan` refuse, so the unpushed commits were not
rescued at all.

### What
`rescue()` builds the temp-index commit only when `take` holds files. With only unpushed commits, HEAD is pushed as
it is. `bin/records/project_copies.py` has no other `git … -- *list` call.

### Files
- `bin/records/project_copies.py`, `tests/test_project_ledger.sh`
- `docs/fixes/records/unversioned-2026-12-14-the-rescue-never-stages-the-whole-tree.md`

### Verified
`bash tests/test_project_ledger.sh` gives 100 passed, 0 failed. The two new cases are:
- a public copy with an unpushed commit and an untracked file: the commit is rescued, the file is not;
- a private copy with an unpushed commit and a held-back `.env`: the commit is rescued, `.env` is not pushed.

On the previous `project_copies.py` both fail (98 passed, 2 failed). The test of the public rescue branch now reads
the branch the ledger recorded for that copy, not the first cleanup ref.

## CHANGE LOG

- **2026-12-14** — opened (the heart's PR loop, on the judge's item).
