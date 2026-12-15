# Batched delivery — twice a day, by a script

A script takes every finished branch, proves it on your machines, and only then opens one pull
request for each repository. No agent does this work, so it costs no tokens.

## What one run does

1. Merges the finished branches into one batch for each repository (`bin/forge/gather.sh`).
2. Runs that repository's fast gate once, and its build once.
3. Installs every app on every named machine, beside what runs there now.
4. Checks each app on each machine, then removes the trial.
5. Opens one pull request for each repository, only if every app passed everywhere.

The script never merges. The reviewer must approve the pull request, and the merge door merges it.

A branch is **finished** when its errand's status says `done:` and `not pushed`, and the branch is
not yet in the base.

## When something goes wrong

| What happens | What the script does |
|---|---|
| A merge conflicts | Tells an agent once, with the folder to mend |
| A gate, build or check fails | Tells an agent once. No pull request is opened |
| A machine does not answer | Names it in the output. The batch waits. No agent is told |
| A call holds a desk when an urgent fix is due | Nothing restarts there. The next urgent run puts it on |
| The base moves before the pull request | Proves the new head on the next run |

The next run resumes the same batch. New finished branches wait until that batch has shipped.

## Urgent fixes

Mark a finished errand, then run the urgent lane:

```bash
bin/forge/batch-delivery.sh mark <errand> security
bin/forge/batch-delivery.sh urgent
```

It merges only the marked errands, tries them on the machines and opens no pull request. It puts the
fix on the machines only when the config says `"urgent": {"install": true}`. The default is off.
The fix's pull request leaves with the next of the two runs.

A fix on the machines stays in every later urgent build until it is in the base. Its commits are
held on a local branch, `urgent/<errand>`, which the lane removes when the fix lands.

Before each `activate` the lane asks that machine's desk (`bin/desk/in-call.sh holder`). A long
`activate` should ask again before it restarts anything, and exit 75 if a call holds the desk. The
example config does this.

The packed batch is removed after each trial and activation. An urgent batch's worktree is removed
once its fix is on every machine, or when a newer set of fixes replaces it. A worktree with
uncommitted changes is kept and named.

## Turning it on

Nothing is on by default.

1. Copy `config/batch-delivery.json.example` to `$YMIR_HOME/config/batch-delivery.json`.
2. Name the machines, the repositories and each app's install, check and remove commands.
3. Look first: `bin/forge/batch-delivery.sh run --dry-run`.
4. Uncomment the three rows in your `config/cron.yaml`, on one machine.

The logs are in the home's `state/batch/logs/`. Tokens and passwords are redacted from them.

## Not built yet

- Branches that finished on another machine do not reach the batch.
- The existing pull request jobs are unchanged and still run.
- The update loop can replace an urgent fix with the latest `main` before its pull request lands.
- `RULES/08` still says a pull request merges as soon as it is green and approved.

## CHANGE LOG

- **2026-12-15** — opened (errand batched-delivery, home plan 391).
- **2026-12-15** — errand rework-1289: urgent fixes are carried until they land, the desk is asked before
  `activate`, bundles and urgent worktrees are removed. Why: the judge's items on pull request 1289.
