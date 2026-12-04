# The delivery queue: every open PR, and every stranded branch

## What it is

One read of every open pull request across your own repositories, with what each is waiting on. A second read lists
every pushed branch that has no open pull request, with a recommendation for each.

## What you need

- `gh`, signed in.
- Your repositories in the project registry (`hodd/identity/projects.yaml`, a `git:` block each). Only repositories
  under your own GitHub login, or marked `git.keep: true`, are read.

## Do it

```bash
bin/forge/delivery-queue.sh prs                       # green first, then red, conflicting, pending, held, draft
bin/forge/delivery-queue.sh branches                  # this repository's stranded branches
bin/forge/delivery-queue.sh branches --repo ~/CodeP/x --days 30
```

| Recommendation | Means |
|---|---|
| delete — merged | Every commit is already on the default branch. |
| delete or reopen | Its PR was closed without merging. |
| gather | It has fresh commits not on the default branch: ship them (`bin/forge/gather.sh`). |
| ask | It has old commits not on the default branch: you decide. |

## Limits

- Read-only: nothing is merged, deleted or gathered.
- A repository `gh` cannot list is named under `unread`.

## CHANGE LOG

- **2026-12-03** — first written (plan 391, phases 1 and 4).
