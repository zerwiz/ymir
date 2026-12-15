#!/usr/bin/env bash
# fork-budget — a hot-path tool reads a list once: forks do not grow with N (plan 448).
gate fork-budget "the fork budget refuses a per-item loop and every hot-path tool stays under it" \
     bash "$ROOT/bin/gates/tests/test_fork_budget.sh"
