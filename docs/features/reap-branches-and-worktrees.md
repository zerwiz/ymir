# Reaping branches and worktrees: sweep what is finished, keep a record of what cannot be got back

Every worker errand makes a branch and a worktree. This page explains how they are cleared away again.

## What it is

Three things work together:

- **The sweep**, `bin/forge/reap.sh`. You run it on one repository. It shows what it would remove, and removes it only
  when you say `--apply`.
- **The end of a seat.** `bin/agents/eindri-control.sh exit <id>` removes the errand's worktree when nothing is owed.
- **The watch.** A daily clock row counts, and wakes the helm when a repository piles up. It never deletes.

## The commands

| Command | What it does |
|---|---|
| `bin/forge/reap.sh <repo>` | Dry run: one table of what would happen. Nothing is removed. |
| `bin/forge/reap.sh <repo> --apply` | Does the rows in that table. |
| `bin/forge/reap.sh <repo> --apply --record <dir>` | The same, writing the record to a folder you name. |

## What the sweep does with each thing

| Thing | State | What happens |
|---|---|---|
| Worktree | Its branch is merged into `origin/main` and the tree is clean | Removed |
| Worktree | Uncommitted changes | Named, and left |
| Worktree | Not merged, detached, locked, or a process stands in it | Left |
| Local branch | Merged, or `origin/<name>` holds all its commits | Deleted |
| Local branch | It holds commits that `origin/<name>` does not, or has no `origin/<name>` | Recorded first, then deleted |
| Local branch | Checked out in a worktree that stays | Left |
| Remote branch | Merged into `origin/main` | Deleted |
| Remote branch | Not merged | Left |

A local-only branch that is already merged is recorded too, so no branch without a twin on origin goes without a line.

## The record

The record is `hodd/data/retired-branches/<date>-<repo>.md` in your home. Each row has the branch, the commit, the
subject, the commit date and whether it was merged. To bring a branch back:

```
git branch <name> <commit>
```

**The limit:** once git has pruned the commit (`git gc --prune`), the row is all that is left. Push work you want to
keep. The record is written to your home but not committed; ship it with `bin/vault/home-sync.sh`.

## The watch

List the repositories to count, one path per line, in `config/reap-repos.txt` in your home. The example is
`config/reap-repos.txt.example`. The clock row, in your `config/cron.yaml`, is:

```
09:20 bin/time/nornir-job-reap-watch.sh
```

It sends one wake when a repository has more than 20 worktrees, more than 100 local branches or more than 100 remote
branches.

## Limits

- **"Merged" means the branch is an ancestor of `origin/main`.** A pull request merged by **squash** does not pass
  that test, so its branch counts as unmerged. On a repository that only squashes, the sweep deletes no remote branch
  from those pull requests, and a seat's exit keeps their worktrees.
- It never judges a dirty worktree. You, or a worker with a brief, decide what in it is real.

## If it does not work

| Message | What to do |
|---|---|
| `refused: the main checkout … is dirty` | Commit or discard the changes in the main checkout, then run again. |
| `refused: origin cannot be read` | Check the network and your GitHub sign-in: `git fetch origin`. |
| `refused: the record … cannot be written` | Nothing was removed. Name a writable folder with `--record`. |
| `kept: origin/<name> (the remote refused, or it moved)` | The branch is protected, or somebody pushed to it. Run the dry run again. |

## CHANGE LOG

- **2026-12-10** — written with the change it documents (plan 403).
