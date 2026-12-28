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

## What happens by itself

- **Each machine builds it.** Every five minutes each machine looks for its marker. When it finds a new one, it builds
  a release, switches to it only when it works, and runs Eir, the contracts and the apps' checks. A machine that is
  on a call waits until the call ends.
- **Each machine answers.** It sends one row back to the machine that cut the candidate: passed, or failed with the
  reason. Read them with `bin/engine/runtime-candidate.sh head` (a line in Saga's head) or in
  `state/runtime-candidate.fleet`.
- **A failure is not repeated forever.** A branch that fails is tried three times, reported, then left alone until
  the branch changes.
- **A silent machine is called out.** If a machine has not answered an hour after it was marked, you are paged, and
  the page carries the one command to run on that machine.
- **Finished work is not forgotten.** A finished branch that has waited two hours outside the candidate is folded
  into a new candidate by the heart, and the fleet is marked again.
- **The merge ends it.** When the pull request merges, each machine clears its marker and follows main again.

## Today's limit

Only Ymir's own candidate is followed this way. An app's own candidate still waits on `apps.sh update --ref`.

See `docs/runbooks/runtime.md`, section *The candidate marker*, for the commands.

## CHANGE LOG

- **2026-12-25** — written with the feature (plan 434 step 7, errand plan434-build).
