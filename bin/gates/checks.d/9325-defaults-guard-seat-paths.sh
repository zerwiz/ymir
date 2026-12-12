#!/usr/bin/env bash
# defaults-guard-seat-paths — the whole tree guesses no home and names no seat's path (2026-12-12: red on main, ungated).
gate defaults-guard-seat-paths "the whole tree guesses no home: every path resolves through the one resolver" \
     bash "$ROOT/.agents/tests/defaults-guard-seat-paths.test.sh"
