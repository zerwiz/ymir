#!/usr/bin/env bash
# card:
#   id: gate-verdict-record
#   does: run the plan 439 gates for the verdict record, expiring holds, rework commit rule and one launch mode
#   when: ci verify; plan 439 guard; change to the judge-to-merge chain
#   run: bin/gates/ci-verify.sh
#   effect: read
# end card
# verdict-record — plan 439: the judge-to-merge chain reads one validated verdict record, holds expire, a rework is
# a commit or rework-empty, and one Claude launch mode is shared by the seat and its liveness check.
verdict_record_check() {
  bash "$ROOT/bin/forge/tests/test_verdict_record.sh" &&
  bash "$ROOT/bin/forge/tests/test_rework_commits.sh" &&
  bash "$ROOT/bin/forge/tests/test_rework_spawn.sh" &&
  bash "$ROOT/bin/forge/tests/test_review_seat_keeper.sh" &&
  bash "$ROOT/bin/agents/tests/test_eindri_revive.sh"
}
gate verdict-record "the verdict record, expiring holds, rework commit rule, one launch mode and a replayed stuck step are guarded" verdict_record_check
