#!/usr/bin/env bash
# build-budget — the disk is a budget: an over-cap cache is reaped, a build refuses under the floor,
# no build keeps a private target (plan 436).
gate build-budget "a share capped target, the floor refusal, and the reaper keep the disk from filling" \
     bash "$ROOT/bin/engine/tests/test_build_budget.sh"
