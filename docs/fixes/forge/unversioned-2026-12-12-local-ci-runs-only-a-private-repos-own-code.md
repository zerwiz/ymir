# local-ci runs only a private repository's own code, and a stopped pass gives its lock back

**Date:** 2026-12-12 · **Component:** forge · **Found by:** the judge on pull request 1127 (three items) and the heart
that gathered it (a fourth: the examples named gates from another repository)

The feature itself — private pull requests get a free `local-ci` commit status, and the seal counts it — landed in
`unversioned-2026-12-12-private-prs-get-a-local-ci-status.md`. This note records the rework that made it safe and
honest about what it runs.

## What broke

1. **The seal test ran another tree.** `bin/agents/tests/test_pr_seal_local_ci.sh` fenced every variable the harness
   needed except `BROKK_ROOT_OVERRIDE`. On a seated machine that variable is set, and `bin/agents/pr-seal.sh` resolves
   its root from it — so the test judged the rollup with the *release* tree's `bin/forge/check-rollup.py`, which
   lacks this change's ranking fix. Measured before the mend: 9 passed, 1 failed (`pending+success`). Gate
   `9327-local-ci` ran the same harness and inherited the same failure.
2. **It would run a stranger's code.** `open_heads` asked `gh` for every open head and `job` fetched
   `refs/pull/<n>/head` and ran the configured commands on the host, under the operator's own `gh` credential. A
   pull request from a fork, or a repository that is not private, therefore put code the operator never asked to run
   on this host (RULES/08.3).
3. **A stopped pass kept running.** `trap 'release_lock' EXIT INT TERM HUP` gave the lock back on a signal but did
   not leave: the pass carried on judging heads, and because it no longer held the lock a second pass could start
   beside it.
4. **The examples named gates that are not here.** `.agents/config/local-ci.yaml.example` and the config block in
   `docs/features/local-ci.md` showed `bin/gates/vendor-sync.sh` and `bin/gates/run-gates.sh`, which exist in a
   repository that has taken the gate pack, not in this one. A reader copying them got two commands that fail.

## The fix

- `bin/agents/tests/test_pr_seal_local_ci.sh`, `test_pr_seal_operator.sh` and `test_pr_seal_own.sh` now unset
  `BROKK_ROOT_OVERRIDE` and then **export it to their own `$ROOT`**, so the seal they exercise is the seal in the tree
  under test — measured 2026-12-12, the same class was in all three harnesses, not only the one the judge named.
- `bin/forge/local-ci.sh`:
  - `open_heads` also reads `isCrossRepository`; a fork head is said in one line and never fetched or run. The
    same question is asked again inside `_job`, the verb that actually fetches and runs — so a head is not run
    because one caller forgot to ask, and an unreadable pull request is refused there rather than assumed ours.
  - `repo_visibility` (`gh repo view <repo> --json visibility`) guards every pass: only `PRIVATE` is judged.
    `INTERNAL`, `PUBLIC`, and a visibility that cannot be read are refused, `check --force` included. A visibility
    that cannot be read exits 1 — unproven is not private.
  - `INT`/`TERM`/`HUP` have their own traps (`on_signal`), which kill the work, give the lock back and exit
    130/143/129. The work now runs as a child that is waited for (`run_waited`), the same shape `bin/heavy-slot.sh`
    uses, because a bash trap only fires between foreground commands; the interval `sleep` goes through it too.
  - The header says all of the above.
- `.agents/config/local-ci.yaml.example` and `docs/features/local-ci.md` name `bash bin/gates/guards.sh --base
  origin/main` and `run: bash bin/gates/ci-verify.sh`, and say whose code the pass will and will not run.

## Test

- `bin/forge/tests/test_local_ci.sh` — 30 checks, five new: a fork head is skipped and posts nothing (not even
  `pending`); `_job` called directly refuses the same head without fetching or running anything; a `PUBLIC` repo is
  refused, says why, and `check --force` refuses it too; an unreadable visibility is refused with exit 1; a pass sent
  `TERM` exits 143 and leaves no lock, and the next pass takes the lock at once. Against the old `local-ci.sh` the
  same file fails 7 checks.
- `bin/agents/tests/test_pr_seal_local_ci.sh` — 10 checks, and now green with a hostile
  `BROKK_ROOT_OVERRIDE=<release tree>` where it was 9/1 before.
- Gate `local-ci` (`bin/gates/checks.d/9327-local-ci.sh`) runs both harnesses.
