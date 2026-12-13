#!/usr/bin/env bash
# project-ledger — the fleet's ledger records every copy, and nothing it does loses a copy's work.
#
# Plan 422, PR 1148. The judge's second round is why this row exists: the suite proved nothing, so the
# rescue pushed to the alphabetically first remote (a fork, not the registered one), carried a committed
# `.env` holding a `ghp_` token with it, and a clean removed a repository whose linked worktree lived
# outside it — that worktree's commit was lost. Each of those is a regression case in the suite now, and a
# Linux-only `ionice` is proved guarded on both seats.
gate project-ledger "the project ledger scans, claims, releases and cleans by the record, and loses no copy's work (plan 422)" \
     bash "$ROOT/tests/test_project_ledger.sh"
