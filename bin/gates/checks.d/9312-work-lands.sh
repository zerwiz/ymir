#!/usr/bin/env bash
# work-lands — a receipt is not landed, a refused push says so first, and the daily landing clock wakes once.
#
# PLAN 410 PART A — finished work waited fifteen days on one disk while its report stood RECEIVED. The Veil's
# receipt now holds an owed push open until a pull request exists, the pre-push hook names a refused branch in
# its first line and wakes the arm once, and `saga-land-warnings.sh --clock` names a finished errand with no PR
# after 24 hours, once.
gate work-lands "a receipt is not landed, a refused push wakes the arm with its branch, and the landing clock rings once" \
     bash "$ROOT/bin/forge/tests/test_landing_owed.sh"
