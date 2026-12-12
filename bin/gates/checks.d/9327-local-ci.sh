#!/usr/bin/env bash
# local-ci — 2026-12-12: hosted CI is off on the private repositories, so their pull requests carry no checks and
# the seal refused them ("no checks reported"). bin/forge/local-ci.sh runs each repo's own commands on every open
# PR head and posts the free `local-ci` commit status. This gate proves the runner (one post per sha, a failure
# names its command, a timeout is a failure, the heavy lane is taken) and that the seal reads the status as a check:
# green on success, a refusal on failure, and a runner's own older pending never hides its newer verdict.
gate local-ci "a local-ci commit status is posted once per head, names a failing command, and the seal counts it as a check" \
     bash -c 'bash "$1/bin/forge/tests/test_local_ci.sh" && bash "$1/bin/agents/tests/test_pr_seal_local_ci.sh"' _ "$ROOT"
