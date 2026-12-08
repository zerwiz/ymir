#!/usr/bin/env bash
# PLAN 401 (2026-12-08): Glitnir's review board reads every project from the operator's registry through
# `warden-policy.py projects`, never one hard-coded repository. Proved against a fenced home: his own
# repositories are watched, an upstream is not, `watch:` overrides per row, and no registry is no list.
gate review-projects "the review board's repositories come from the registry: own watched, upstream not, watch: overrides, no registry is no list" \
     bash "$ROOT/bin/forge/tests/test_review_projects.sh"
