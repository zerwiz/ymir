#!/usr/bin/env bash
# ship-watch-lean — the ship watch asks only the repositories that hold an open pull request (plan 409 §5, 2026-12-12).
gate ship-watch-lean "ship-watch searches open pull requests once per owner and asks only the repositories that hold one, and asks them all when the search fails" \
     bash "$ROOT/bin/forge/tests/test_ship_watch_lean.sh"
