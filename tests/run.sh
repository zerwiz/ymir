#!/usr/bin/env bash
# Run every Snotra door test. Exit non-zero if any fails.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
for t in test_fleet_doors_loopback.sh test_heart_doors.sh test_plan_finds_the_shelf.sh test_snotra_store.sh test_ping_room.sh test_snotra_autojoin.sh test_snotra_bot.sh test_snotra_live_status.sh test_utgard_box.sh test_utgard_lane.sh test_model_allow.sh test_relaunch_one_seat.sh test_acclaim_well.sh test_heimdall_named_user.sh test_plans_state.sh test_review_spawn_data_home.sh test_eindri_seat_refuses_a_word.sh test_home_contract_parse.sh test_reap.sh test_reap_record.sh test_reap_watch.sh test_eindri_exit_worktree.sh; do
  printf '\n=== %s\n' "$t"
  bash "$HERE/$t" || fail=1
done
printf '\n%s\n' "$([ "$fail" -eq 0 ] && echo 'all suites passed' || echo 'a suite failed')"
exit "$fail"
