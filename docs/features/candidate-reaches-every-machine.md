# A new candidate reaches every machine without anyone doing it by hand

When Ymir changes, the change is tried on every machine before its pull request opens (RULES/59). This page says what
you do and what happens by itself.

## What you do

Cut the candidate:

```bash
bin/forge/gather.sh --finished --candidate --plan <n>
```

That is all. It pushes one branch with no pull request and marks this machine. It also marks every other machine in
the fleet, over that machine's own connection.

An app's candidate is cut the same way from the app's clone (set `GATHER_REPO` to it, or run from that clone):

```bash
GATHER_REPO=<app clone> bin/forge/gather.sh --finished --candidate --plan <n>
```

## What happens by itself

- **Each machine builds it.** Every five minutes each machine looks for its marker. When it finds a new one, it builds
  a release, switches to it only when it works, and runs Eir, the contracts and the apps' checks. An app candidate's
  marker names the app, so the tick installs it with `bin/apps/apps.sh update <app> --ref <candidate>` on every
  machine that carries it (and records `n/a` where it does not). A machine that is on a call waits until the call ends.
- **Each machine answers.** It sends one row back to the machine that cut the candidate: passed, or failed with the
  reason. The row is `bin/forge/candidate-table.py`'s JSON format, kept at
  `state/runtime-candidate.rows/<branch>/<machine>.json` beside the standing in `state/runtime-candidate.fleet`.
  Build the table with `bin/forge/candidate-table.py --head <sha> --expect <machines> rows/*.json`; Saga's head
  (`bin/engine/runtime-candidate.sh head`) carries the count.
- **A failure is not repeated forever.** A branch that fails is tried three times, reported, then left alone until
  the branch changes.
- **A silent machine is called out.** If a machine has not answered an hour after it was marked, you are paged, and
  the page carries the one command to run on that machine. If the page itself cannot be sent, the machine is not
  marked silent and the next watch tries the page again.
- **Finished work is not forgotten.** A finished branch that has waited two hours outside the candidate is folded
  into a new candidate by the heart, and the fleet is marked again.
- **The merge ends it.** When the pull request merges, each machine clears its marker and follows main again.

## Both kinds of candidate

Ymir's own candidate and each app's candidate are followed the same way: the marker names the branch (and the app,
when it is an app candidate), each machine's loop builds or installs it and answers with a candidate-table row, and
the merge clears the marker.

See `docs/runbooks/runtime.md`, section *The candidate marker*, for the commands.

## CHANGE LOG

- **2026-12-25** — written with the feature (plan 434 step 7, errand plan434-build).
- **2026-12-28** — rework of PR #1324: app candidates and `apps.sh update --ref`, candidate-table JSON rows, retried
  pages. Source: judge report on head d877b8cc7f75.
