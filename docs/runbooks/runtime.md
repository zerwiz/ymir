# Runbook — the runtime: a pinned checkout, one deploy verb, a ward

The services Ymir keeps running must execute **a commit**, never a working tree. A checkout that agents switch
branches in is not a runtime: a `git checkout` changes the code your scheduler, your memory bridge and your
watchers are running, with no approval and no restart.

## The shape

```
runtime[4]{piece,what}
  "the checkout","a clone (default ~/ymir-runtime) that only ever stands on your default branch"
  "the units","the long-running services point at that clone — never at the tree you work in"
  "the door","bin/engine/runtime-deploy.sh moves it, installs its dependencies, restarts and proves"
  "the ward","bin/gates/guards/runtime-pinned-guard.sh fails when a unit names a working tree"
```

## Commands

```bash
bin/engine/runtime-deploy.sh --check    # what the units run, against origin/main — changes nothing
bin/engine/runtime-deploy.sh            # move · install deps · restart · prove · print the commit
bin/gates/guards/runtime-pinned-guard.sh check
```

`--check` prints `deployed <running> <merged>` or `STALE`, and exits non-zero when they differ. A deploy proves
each unit **by its own state**: a long-running service must be `active/running`, and a `oneshot` that exits 0 is
`inactive/dead` — correct, not a failure.

## The candidate marker

While a RULES/59 candidate waits to merge, a marked machine stays on it through every update and every Eir mend.
The branch is chosen in this order: the marker, then `YMIR_RUNTIME_BRANCH`, then `main`.

```bash
bin/forge/gather.sh <errands> --candidate --plan <n>     # push the candidate, no PR, and mark this machine
bin/engine/runtime-candidate.sh enrol <branch>           # mark another machine, then run runtime-deploy.sh
bin/engine/runtime-candidate.sh show                     # what the pin follows, and why
bin/engine/runtime-candidate.sh clear                    # leave the candidate by hand
bin/engine/candidate-follow.sh enrol-fleet <branch> [--app <id>]  # mark every other machine over its road (gather.sh --candidate does it)
bin/engine/candidate-follow.sh tick                      # this machine's own loop: build, flip or update the app, check, send the row
bin/engine/candidate-follow.sh watch                     # page a machine that has been silent for an hour
bin/engine/candidate-follow.sh fold [--dry-run]          # fold finished branches that waited two hours into the next candidate
bin/forge/candidate-table.py --head <sha> --expect m1,m2 rows/*.json  # the per-machine table from the JSON rows
```

**Enrolment is automatic.** Cutting the candidate marks every machine in the fleet registry over its own road. Each
machine's Nornir loop (`@every:5 bin/engine/candidate-follow.sh tick`) sees its marker, builds and flips a release,
runs Eir, the contracts and the apps' checks, and sends its candidate-table JSON row to the machine that cut the
candidate, which keeps the rows in `state/runtime-candidate.rows/<branch>/<machine>.json` and their standing in
`state/runtime-candidate.fleet`. A call on the desk defers the move. A head that fails is tried three times,
reported, and left alone until the head moves. A machine with no row an hour after it was marked pages
(`runtime-candidate-silent`) with the by-hand command. The heart's `@heart @every:15 ... fold` row gathers finished
branches that waited two hours outside the candidate into the next one.

An app candidate is cut by running `gather.sh --candidate` with `GATHER_REPO` at the app's clone. The marker names the
app, each machine's tick runs `apps.sh update <app> --ref <branch>` (or records `n/a` where the app is not installed),
and the JSON row carries the app column. The Ymir pin ignores an app-candidate marker.

The marker is `state/runtime-candidate` in the home, one per machine and never committed. The merge clears it. If no
merge door told a machine, its next update finds the merge and clears it. A marker older than 7 days, or whose branch
is gone from origin, pages with the command to clear it.

## Configuration

`$YMIR_HOME/config/runtime.env`:

```
YMIR_RUNTIME_DIR="$HOME/ymir-runtime"
YMIR_RUNTIME_BRANCH="main"
```

Read by the deploy door, the ward, and the harness installers, so the extensions an agent loads and the commit a
deploy proved are the same one.

## What goes wrong

- **A fresh clone has no `node_modules`.** Node-based tools die with `Cannot find package '…'`. The deploy installs
  the closure (`npm ci --omit=dev`); if that fails, run it in the checkout by hand.
- **A unit drifts back to the working tree.** Something re-rendered it. Run the ward, then the deploy; if it
  recurs, find the renderer rather than editing the unit twice.
- **A unit runs a shell script with the wrong interpreter** (`python3` on a `bash` file). Compare `ExecStart=` with
  the file's shebang.

## Why not containers

A container bind-mounting the same working tree inherits the same drift. Containers answer *isolation of
untrusted code*; version discipline is a checkout problem. See `RULES/02` §7 and `RULES/05`.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-15** — plan 434 (errand candidate marker): added *The candidate marker*. Why: scheduled updates moved
  machines off the RULES/59 candidate. Source: plan 434.
- **2026-12-25** — plan 434 step 7 (errand plan434-build): *The candidate marker* now covers automatic enrolment, the
  5-minute loop, the silent-machine page and the fold. Why: enrolment by hand left the heart out. Source: plan 434.
- **2026-12-28** — rework of PR #1324: app candidates (`enrol --app`, `apps.sh update --ref`), candidate-table JSON
  rows and the per-machine table command, retried failed pages, fold fetch in the pin. Source: judge report on head
  d877b8cc7f75.
