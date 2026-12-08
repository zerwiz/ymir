#!/usr/bin/env bash
# PLAN 401 (2026-12-08, the Allfather's word: "somebody needs to merge also"): Seal in Glitnir merges, through
# bin/agents/pr-seal.sh's operator road. Proved with a fake gh and a fenced home: his click merges once, pinned to
# the head he saw, with a Runes entry and a wake; a foreign repository, a red or pending gate, a draft, a hold
# label, a moved head, the .seal-hold brake and a wrong gh identity never merge.
gate pr-seal-operator "the operator's click merges once at the head he saw; red, pending, draft, hold, moved head, foreign repo, wrong identity never merge" \
     bash "$ROOT/bin/agents/tests/test_pr_seal_operator.sh"
