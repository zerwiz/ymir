# Stranded work — find what never reached a remote, and bring it where it can be gathered

## What it is

A worker can finish and leave its work on one disk: a commit that no remote holds, or files nobody committed.
This door finds both, in every clone your errand records name, including a worktree on a detached HEAD.

It can then **rescue** commits: it copies them into the checkout you name, on a new local branch called
`stranded/<name>-<sha>`. `bin/forge/gather.sh` can gather that branch into a pull request.

It never pushes, never commits, and never changes the place the work came from. Uncommitted files are only named.

## What you need

- `git` and `python3`.
- Errand records in your home (`state/*.meta`), or repositories you name with `--repo`.

## Do it

See what is stranded:

```bash
python3 bin/forge/stranded.py list
```

See what a rescue would do, then do it:

```bash
python3 bin/forge/stranded.py rescue --into <your checkout>
python3 bin/forge/stranded.py rescue --into <your checkout> --apply
```

Gather one rescued branch:

```bash
bin/forge/gather.sh stranded/<name>-<sha>
```

Read a branch before you gather it. A rescued commit may be old, unfinished or already replaced.

## What is not judged

- A commit younger than 4 hours (`--min-age-hours`).
- A directory where an agent is working or blocked, as herdr reports it.
- A commit whose patch is already on the remote's default branch.
- A repository with no remote.

## If it does not work

| Symptom | Look at |
|---|---|
| work you expected is missing | its age, or an agent still working in that directory |
| old work listed that was merged | that clone has not fetched since the merge, or it landed as a squash of several commits |
| `unread:` lines | git did not answer in time there (`YMIR_STRANDED_BOUND`, seconds) |

## CHANGE LOG

- **2026-11-28** — written with the door (plan 391).
