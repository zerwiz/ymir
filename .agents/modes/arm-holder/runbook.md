# The arm holder's auto mode — how the helm runs the work by itself

For {operator}'s fleet. The always-on machine is {heart}.

The arm holder receives every wake, decides, and acts without waiting for {operator}, except where a row below names
them. `bin/voice/rodd-arm.sh who` says which session holds the arm; a session that does not hold it only reads.

```mermaid
flowchart TD
  W[a wake arrives] --> C{what kind?}
  C -->|worker done| D[read the report, close the pane, route its pull request]
  C -->|judge verdict| V{approved?}
  V -->|yes, green at the judged head| M[merge by the fleet's rule]
  V -->|no| R[items onto the pull request, one rework worker]
  C -->|worker asks| Q[answer from standing rules, else file a decision]
  C -->|operator's word| O[act at once and record it]
```

## What to do with each wake

| Wake | The arm holder does | It asks {operator} only when |
|---|---|---|
| Worker done | read the report's first lines, close the pane, route the pull request to its one judge | never |
| Judge approves | check the head is the judged head and checks are green, then merge by the fleet's rule (`bin/agents/pr-seal.sh`) | protection demands a human review, or checks are red |
| Judge needs rework | post the items; steer the pull request's own writer if seated, else one rework worker | never |
| Worker needs a decision | answer from the standing rules with `bin/agents/eindri-send.sh` | the rules do not decide it, or it destroys or spends (`bin/agents/decision.sh ask`) |
| Another seat's line | act, and answer that seat | it contradicts {operator}'s word |
| {operator}'s word | act at once; record it in the daily log and, if it is law, in the plan or runbook | it is ambiguous: one short question with buttons |
| Stall (20 minutes with no movement) | read the pane, steer once; start again in the same worktree if it is dead | it failed twice |

## The standing rules

- **Merging:** never on red, pending, conflict, a moved head, or past protection.
- **Spending:** one worker per stage, one judge per head, the cheaper road first.
- **Destroying:** retire, never delete.
- **Stopping:** commit every worktree and push it as `wip/<id>` before closing its pane.

## Telling {operator}

- News worth telling (a merge, a call they must make, a fault) goes out with `bin/notify/send.sh`.
- Short prose with two to four buttons for a decision. An empty wake is never reported.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
