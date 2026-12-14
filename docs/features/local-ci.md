# Local CI — private pull requests get checks without paid CI

## What it is

`bin/forge/local-ci.sh` runs a repository's own check commands on every open pull request head, on
the heart, and posts the result back to GitHub as a **commit status** named `local-ci`.

A commit status is free on every GitHub plan. It shows on the pull request like any check, and it
appears in `statusCheckRollup`, which is what the seal reads. So a private pull request is green or
red again, and the seal can judge it.

## Why it exists

On 2026-12-12 hosted Actions were turned off on every private repository, because their minutes are
a paid feature there. Public repositories keep their free Actions.

After that, a private pull request carried no checks at all. The seal (`bin/agents/pr-seal.sh`)
refused every one of them with "no checks reported". This tool gives them a check again, run on a
machine the house already has.

## What it does, per pull request head

1. It reads the open pull requests of each configured repository with `gh`, and skips a repository
   that is not private (see below).
2. It skips a head that already carries a `local-ci` verdict, and a head that comes from a fork. Each
   head is judged once.
3. It posts `pending`.
4. It takes a heavy lane (`bin/heavy-slot.sh`), so a run never stands beside a build on a small
   machine. If every lane stays held for an hour, the head stays `pending` and the next pass takes it.
5. It fetches the head into a cached bare clone under `$XDG_CACHE_HOME/ymir/local-ci/` and checks
   it out into a scratch worktree.
6. It runs the commands in order, each with its own timeout. A timeout is a failure.
7. It posts `success`, or `failure` with a description naming the first command that failed, for
   example `failed (exit 1): bash <the repo's style test>` or
   `timed out after 900s: bash <the repo's tree gate>`.

A pass that dies leaves its `pending` behind. The next pass takes that head over and finishes it
without posting `pending` again. A pass that cannot fetch a head posts no verdict and tries again
next time. Passes never overlap on one machine.

## The config

The config is private and lives in the home, never in this repository:
`<home>/config/local-ci.yaml`. The template is
[`config/local-ci.yaml.example`](../../config/local-ci.yaml.example).

```yaml
version: 1
timeout: 900                  # seconds per command (default)
repos:
  - repo: owner/name
    commands:
      - bash bin/gates/guards.sh --base origin/main
      - run: bash bin/gates/ci-verify.sh
        timeout: 2400         # one command may carry its own
```

A repo entry may name `host: <machine>` (`hostname -s`). It is then judged on that machine only, so a heavy
repository is proved where its builds belong. An entry without `host` is the heart's.

A home without the file is not a fault. The pass says "no config" and does nothing.

## Commands

| Command | What it does |
|---|---|
| `bin/forge/local-ci.sh run --once` | One pass over every configured repository (what the timer runs) |
| `bin/forge/local-ci.sh check <owner/repo> <pr>` | Judge one pull request now |
| `bin/forge/local-ci.sh check <owner/repo> <pr> --force` | Run it again and post a new verdict, even on a judged head |
| `bin/forge/local-ci.sh status` | The config it read, the last verdicts, and the heavy lanes |

The full log of each run is in `<home>/state/local-ci/logs/<owner>_<repo>/<sha>.log`. Every verdict
is one row in `<home>/state/local-ci/ledger.tsv`.

## The timer

The unit `local-ci` (in `config/units.yaml`) runs one pass every 10 minutes. Off the heart, that pass judges
only the repos whose `host` names the machine. To seat it:

```bash
bin/engine/units.sh write local-ci
systemctl --user enable --now local-ci.timer
```

## How the seal reads it

The seal and its judge read the newest row per check (`bin/forge/check-rollup.py`). A `local-ci`
status counts like any other check:

- `success` is green.
- `failure` or `error` is a refusal that names `local-ci`.
- `pending` waits.
- With no status at all, the seal still says "no checks reported" and refuses.

A commit status is an event, not a run. Each `pending` and each verdict has its own timestamp. So
the newest timestamp is the verdict, and the runner's own earlier `pending` never hides its later
`success`. A status with no timestamp that says `pending` still makes the seal wait.

## What to know before you switch it on

- It runs the pull request's own code on the heart, as your user, outside a sandbox. So it only runs
  code the repository's own owner wrote:
  - a repository whose visibility is not **private** is refused, and so is one whose visibility cannot
    be read. `check` refuses it too, `--force` included;
  - a head that `gh` marks `isCrossRepository` — a pull request from a fork — is skipped, because that
    code belongs to another repository. The same question is asked again by the step that fetches and
    runs a head, so no caller can reach the runner around it.
  Each skip is said in one line, so a refused repository and a skipped fork read differently from a
  pass that ran and judged.
- It uses the `gh` login on the heart, both to read and to fetch. That login needs write access to
  commit statuses on each listed repository.
- A pass that is stopped with `INT`, `TERM` or `HUP` gives its lock back and leaves (exit 130, 143 or
  129). It never keeps running without the lock, so two passes cannot overlap.

Test: `bin/forge/tests/test_local_ci.sh` and `bin/agents/tests/test_pr_seal_local_ci.sh` (gate `local-ci`).

## CHANGE LOG

- **2026-12-12** — an Eindri, for the operator: page written with the tool. Why: hosted CI was turned off
  on the private repositories and the seal refused their pull requests. Source: the counsellor's errand.
- **2026-12-12** — an Eindri, on a judge's rework of pull request 1127: the page now says that a
  non-private repository is refused and a fork head skipped (the head's code runs on this host), that a
  stopped pass gives its lock back and leaves, and its command examples name gates that exist
  (`guards.sh --base origin/main`, `ci-verify.sh`) instead of names from another repository.
- **2026-12-14** — Eindri plans-410-425: `host:` per repo, and the unit may be seated off the heart (plan 418).
