#!/usr/bin/env bash
# seal-road — a stacked PR is moved before its base is deleted, and the merge-commit marker is read and written by
# REST where `gh pr view` and `gh pr edit` fail on the retired Projects (classic) field (plan 410, 2026-12-11).
gate seal-road "a stacked PR is retargeted before its base branch is deleted; the batch marker is read by REST; a PR body is written by REST and read back" \
     sh -c 'bash "$1/bin/gates/tests/test_merge_method.sh" && bash "$1/bin/forge/tests/test_pr_body.sh" && bash "$1/bin/forge/tests/test_pr_read_back.sh"' _ "$ROOT"
