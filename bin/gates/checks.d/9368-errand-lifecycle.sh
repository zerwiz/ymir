#!/usr/bin/env bash
# errand-lifecycle — one lifecycle record per errand; closed is terminal and every reader uses it (plan 438).
gate errand-lifecycle "one lifecycle record per errand: no re-seat, no resume, no idle marker after close" \
     bash "$ROOT/bin/agents/tests/test_errand_lifecycle.sh"
