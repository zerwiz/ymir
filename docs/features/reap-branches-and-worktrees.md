# Reaping branches and worktrees: sweep what is finished, keep a record of what cannot be got back

Every worker errand makes a branch and a worktree. This page explains how they are cleared away again.

## What it is

Three things work together:

- **The sweep**, `bin/forge/reap.sh`. You run it on one repository. It shows what it would remove, and removes it only
  when you say `--apply`.
- **The end of a seat.** `bin/agents/eindri-control.sh exit <id>` removes the errand's worktree when nothing is owed —
  when its branch is landed in the repository's own `origin/HEAD` and the tree is clean.
- **The watch.** A daily clock row counts, and wakes the helm when a repository piles up. It never deletes.

## The commands

| Command | What it does |
|---|---|
| `bin/forge/reap.sh <repo>` | Dry run: one table of what would happen. Nothing is removed. |
| `bin/forge/reap.sh <repo> --apply` | Does the rows in that table. |
| `bin/forge/reap.sh <repo> --apply --record <dir>` | The same, writing the record to a folder you name. |
| `bin/forge/reap.sh <repo> --base <branch>` | Judges against `origin/<branch>` instead of the repository's default. |

## The base it judges against

Everything below is judged against ONE base: the repository's own default branch (`origin/HEAD`), or the one you
name with `--base`. There is no guess: a repository whose default is `preview` is read as preview, and one whose
`origin/HEAD` cannot be resolved is refused, not assumed to be `main`. Set it once with
`git -C <repo> remote set-head origin -a`, or pass `--base` each time.

## What the sweep does with each thing

| Thing | State | What happens |
|---|---|---|
| Worktree | Its branch is landed in the base and the tree is clean | Removed |
| Worktree | Uncommitted changes | Named, and left |
| Worktree | Not landed, detached, locked, or a process stands in it | Left |
| Local branch | Landed, or `origin/<name>` holds all its commits | Deleted |
| Local branch | It holds commits that `origin/<name>` does not, or has no `origin/<name>` | Recorded first, then deleted |
| Local branch | Checked out in a worktree that stays | Left |
| Remote branch | Landed in the base | Deleted |
| Remote branch | Not landed | Left |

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

- **"Landed" means the base holds every patch of the branch** — ancestry first, then patch identity
  (`git cherry` empty). A pull request merged by **squash** keeps a different commit and the same change, so its branch
  is landed and is swept. The limit is the width of `git cherry`: a one-commit branch squashed onto the base is proven
  landed; a branch of many commits folded into one is not, and is left (and shown as not landed).
- **A worktree outside the repository's `.yggdrasil/` is not a seat's to remove.** `eindri-control.sh exit` only reaps a
  linked worktree under `.yggdrasil/`; a checkout elsewhere is left for `reap.sh`.
- It never judges a dirty worktree. You, or a worker with a brief, decide what in it is real.

## If it does not work

| Message | What to do |
|---|---|
| `refused: the main checkout … is dirty` | Commit or discard the changes in the main checkout, then run again. |
| `refused: origin cannot be read` | Check the network and your GitHub sign-in: `git fetch origin`. |
| `cannot resolve origin/HEAD …` | The repository's default is not set. Run `git -C <repo> remote set-head origin -a`, or name it: `--base origin/<branch>`. |
| `refused: the record … cannot be written` | Nothing was removed. Name a writable folder with `--record`. |
| `kept: origin/<name> (the remote refused, or it moved)` | The branch is protected, or somebody pushed to it. Run the dry run again. |

## CHANGE LOG

- **2026-12-10** — written with the change it documents (plan 403).
- **2026-12-10** — rework of PR #1021 after the judge's list: `--base` and the repository's own `origin/HEAD` replace
  the assumed `origin/main`; "merged" is now patch identity, so a squash-merged branch and its worktree are swept; the
  Limits section says what that proof does and does not cover, and where a seat is allowed to remove a worktree. Source:
  the judge's items 2–3 on PR #1021 and plan 403 §6.
