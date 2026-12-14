# The PR sweep — every open pull request into main, safely, with few tokens

For {operator}'s fleet. The always-on machine is {heart}.

```mermaid
flowchart LR
  L[list open PRs, every repo] --> S[one sweep worker: carry, superseded or stale]
  S --> J[one judge for the whole list]
  J -->|approve and green at the judged head| M[merge, close what it carries]
  J -->|needs rework| R[one rework worker for every item]
  R --> J2[judge only the change since the judged head]
  J2 --> M
```

## The rules of the mode

| Rule | Why |
|---|---|
| One worker per stage, never one per pull request | every seat costs tokens before it reads a line |
| One judge for the whole list | it also compares the pull requests side by side |
| A re-judge reads only what changed since the judged head | the rest was already judged |
| A head a worker is still changing is not judged yet | it will move again |
| Merge only what is approved and green at the judged head, by the road your fleet's merge rule names | RULES/08 |
| Never merge over red; name a red that main already has | the next reader must know |
| A repository that demands a human review is {operator}'s call | the agent never bypasses protection |
| Superseded and stale pull requests get a comment with the reason; close them after {operator} has seen the list | nothing is lost to a guess |
| Repositories another seat is working are left out and named | two writers never share an area |

## The steps

1. **List.** `gh search prs --owner <owner> --state open --json repository,number,title,author,updatedAt`.
2. **Sweep.** Brief one worker with template A: `bin/agents/erindi-brief.sh pr-sweep <repo> --mode direct-PR`, then
   `bin/agents/einherjar-spawn.sh pr-sweep <project> --mode direct-PR`.
3. **Judge.** One judge seat with template B (`bin/forge/judge-merge.sh` where it serves).
4. **Merge** each approved pull request that is green at its judged head; close what it carries with "carried by #N".
5. **Rework.** One worker, template C, every item in one errand. The re-judge follows template D.
6. Repeat 4 and 5 until only {operator}'s calls are left, then send that list.

## Template A — the sweep worker

> Bring every open pull request into main, safely and with as few tokens as possible. You are one worker; start no
> other agents and no judges. Per repository, decide for each pull request: carry, superseded (name by what) or stale
> (say why). One carried pull request: bring its base in and push to its own branch. Two or more: cut a gather branch
> from the default branch, merge them one at a time, resolve conflicts, open one pull request that lists what it
> carries, and comment "carried by #N" on each. Run the repository's tests once. Never merge. Public repositories stay
> agnostic. Report one row per pull request.

## Template B — one judge for a list

> You are one judge for a list of pull requests. Change no code, start no agents, merge nothing. For each: the diff
> (file list first when large, then the risky files) and `gh pr checks`. Block only on correctness, security, private
> data in a public repository, data loss, or a broken build main does not already have. Style is a comment. Report one
> row per pull request: number, approve or needs-rework, head, items with file and line. Post each row on its pull
> request.

## Template C — one rework worker for every item

> You are one worker for several reworks, one after another, from the judge's report. Use the pull request's own branch,
> fix, run the repository's tests once, push to the same branch (no force), and comment the new head. If one grows past
> about an hour, stop on it and say what is left.

## Template D — the re-judge

> Judge only the change since the judged head and whether each earlier item is closed.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
