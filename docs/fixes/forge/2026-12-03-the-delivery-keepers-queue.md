# Forge: one queue of open PRs across the fleet, and a recommendation for every stranded branch

**Plan 391, phases 1 and 4. Built 2026-12-03.**

## Why

Pull requests piled up across repositories with no single place to see them. The session head listed 70+ pushed
branches with no PR, and gave no advice on what to do with each.

## What changed

`bin/forge/delivery-queue.sh` (new, engine `bin/forge/delivery-queue.py`). Both views are read-only.

| Verb | What it shows |
|---|---|
| `prs [--json]` | Every open PR in every **kept** repository the registry names (the operator's own login, or `git.keep: true`, the rule the judge's merge door uses). The state comes from GitHub's own fields: green, red, conflicting, pending, held or draft. Each row says what it waits on, and a green PR names its merger from `handling.delivery`. Green comes first. |
| `branches [--repo <path>] [--days N] [--json]` | Every pushed branch with no open PR, with one recommendation: delete (merged), delete or reopen (its PR was closed), gather (fresh commits), or ask (old commits; the operator decides). |

No repository is named in the code. A repository that `gh` cannot list is named as `unread`.

## Tests

`bin/forge/tests/test_delivery_queue.sh` (new), 8 checks: an upstream is not read, green comes first with its merger,
each other state is named, the four branch recommendations, and a branch with an open PR is left out.

Measured on the dev machine: five open PRs across the kept repositories, all green and waiting on the operator.

## Waits

The keeper's charter and home (phase 2), shared Actions (phase 3), and §6's two questions.
