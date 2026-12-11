#!/usr/bin/env bash
# close-names-its-pr — an errand close records done with its pull request as the evidence (2026-12-11).
gate close-names-its-pr "an errand close names its PR and the PR is its evidence: done is recorded, a closed or unfound PR is unproven" python3 "$ROOT/bin/agents/tests/test_acclaim_pr_close.py"
