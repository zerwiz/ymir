#!/usr/bin/env bash
# indexer-exclude — the desktop indexer step adds and never removes, and writes only on --apply (2026-12-03).
gate indexer-exclude "the desktop indexer step adds build and worktree folders, never removes, writes only on --apply" \
     bash "$ROOT/bin/desktop/tests/test_indexer_exclude.sh"
