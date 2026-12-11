#!/usr/bin/env bash
# pr-watch-severity — a pull request is TOLD at MEDIUM; HIGH is kept for trouble (2026-12-11).
#
# A PR at HIGH rings the phone, and a house that rings the phone for its own news is a house
# nobody listens to. `tests/forge/` lies outside pyproject's `testpaths` and no gate file named
# this test, so the severity could drift back to HIGH with CI green — the same fault
# 9230-pr-seal-own.sh mended on 2026-12-06 (a test that exists and CI never runs).
if command -v uv >/dev/null 2>&1 || [ -n "${CI:-}" ]; then
  gate pr-watch-severity "a pull request is told at MEDIUM — HIGH is kept for trouble" \
       uv run --quiet --frozen --project "$ROOT" pytest -q tests/forge/test_pr_watch_severity.py
else
  printf '  "%s","SKIP","%s"\n' pr-watch-severity "no uv on this machine — CI runs the forge's tests"
fi
