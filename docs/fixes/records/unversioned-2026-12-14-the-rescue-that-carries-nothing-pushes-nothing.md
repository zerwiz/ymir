## records · unversioned · 2026-12-14 — a rescue that carries nothing pushes nothing and marks no rescue

### Why
The judge of #1148 probed a copy of a public project whose only work was one untracked file. The rescue built no commit
(`take` was empty) but pushed `HEAD` anyway, so `cleanup/<date>` was made equal to the remote's own `main`: an empty
cleanup branch, a pull request asked for over nothing, and `rescued` set on the copy. From then on the digest filtered
the copy out (`rescued.at` newer than its last touch) and the next clean said "its work was rescued", so work that
lives only on disk went silent — the exact opposite of what the ledger is for.

### What
1. `rescue()` now measures what a push would really carry: the files it may commit, the commits of `HEAD` that no remote
   holds (`commits_on_no_remote`), and — for a repository, not a worktree — other local branches with commits on no
   remote. With nothing to carry it pushes nothing, asks for no pull request, sets no `rescued` mark, and prints
   `keep <path> — nothing to carry: … stayed on disk; nothing was pushed and no rescue is recorded`.
2. The files a rescue leaves on disk are recorded on the copy as `held_back` (`at`, `count`, `files`) whenever the
   held-back list is not empty, and the copy keeps the mark through later scans (`inspect()` preserves it, and drops it
   once nothing is dirty any more). `config/projects.schema.json` describes it beside `rescued`.
3. Other local branches are now pushed even when the copy's own head carries nothing; they alone do not earn a
   `rescued` mark, because the copy's own work is still on disk. A pull request is opened only for a `cleanup/` branch
   that was actually pushed.
4. The digest needed no change: with no `rescued` mark the copy stays inside its "unclaimed copies hold unpushed or
   uncommitted work" line. `clean` says why it stays, and its "already rescued" line now names how many files are held
   back on disk, so a partially rescued copy is not silent either.

### Files
- `bin/records/project_copies.py` — `commits_on_no_remote()`, `rescue()`, `inspect()`, the clean re-plan line.
- `.agents/config/projects.schema.json` (`config/projects.schema.json`) — `$defs.copy` gains `held_back`.
- `tests/test_project_ledger.sh` — a copy (`pubonly`) of a public project whose only work is one untracked file.
- `docs/features/the-project-ledger.md` — the Rescue bullet states the three kinds of remote.

### Verified
- `bash tests/test_project_ledger.sh`: **98 passed, 0 failed**. On the judged head's `project_copies.py`: 93 passed,
  5 failed — the new cases (the plan says nothing is carried, no `cleanup/` ref on the remote, no `rescued` mark and a
  `held_back` record, the next plan still names it, the digest still names it).
- `bash tests/test_projects_status.sh`: 26 passed.

## CHANGE LOG

- **2026-12-14** — opened (the rework of #1148, judge item 1).
