# Private pull requests get a free `local-ci` commit status, and the seal counts it

**Date:** 2026-12-12 · **Component:** forge · **Found by:** the counsellor's errand, after hosted CI was turned off on
the private repositories

## What broke

Hosted Actions minutes are a paid feature on private repositories, and on 2026-12-12 they were turned off there.
From then on a private pull request carried no checks, and `bin/agents/pr-seal.sh` refused every one with
"no checks reported". Nothing in the house could give them a check back.

There was also a latent fault in `bin/forge/check-rollup.py`. It ranks an unfinished row above every finished one,
which is right for a check run (a queued run has no start time). But a commit status is an event with its own
timestamp. If the rollup ever carried a runner's own `pending` beside its later `success`, the seal would read the
head as pending for ever.

## The fix

- `bin/forge/local-ci.sh` (`run [--once]`, `check <owner/repo> <pr> [--force]`, `status`). For each repository in
  the home's `config/local-ci.yaml`, it lists the open pull requests. For each head with no `local-ci` status, it
  posts `pending`, takes a heavy lane, checks the head out from a cached bare clone into a scratch worktree, runs the
  configured commands each under a timeout, and posts `success` or `failure` naming the first failing command. A head
  is judged once (GitHub's own status and a local done marker both say so); `--force` judges it again.
- Template: `config/local-ci.yaml.example`. The live file is the home's.
- Unit `local-ci` in `config/units.yaml`: a timer every 10 minutes, role heart, `gate: heart`.
- `check-rollup.py`: a StatusContext with a timestamp is ranked by that timestamp, so the newest status is the
  verdict. One with no timestamp keeps the old rule: an unstamped `pending` still makes the door wait.
- Gate `local-ci` (`bin/gates/checks.d/9327-local-ci.sh`). Feature page: `docs/features/local-ci.md`.

## Test

- `bin/forge/tests/test_local_ci.sh` (20 checks), with a stub `gh` that keeps statuses per sha and real git
  against local bare repositories: a green head posts pending then success, in a checkout of that head; a second
  pass posts nothing; `--force` posts again; a failure names its command; a timeout is a failure and is cut short;
  a stale pending is taken over without a second pending; another context does not count; a held heavy lane leaves
  the head pending.
- `bin/agents/tests/test_pr_seal_local_ci.sh` (10 checks): `local-ci=success` merges on the operator's road and reads
  green in the watch; `failure` and `error` are refusals naming `local-ci`; `pending` waits; an older pending beside a
  newer success is green (the old `check-rollup.py` fails this one); a green `local-ci` never hides another red check.
- `check-rollup.py --selftest` gained five status cases (14 in all). `test_check_rollup.sh`,
  `test_pr_seal_operator.sh` and `test_pr_seal_own.sh` still pass.

## After merge

Nothing runs until the heart has the home's `config/local-ci.yaml` and the unit is written and enabled there
(`bin/engine/units.sh write local-ci`, then `systemctl --user enable --now local-ci.timer`).
