#!/usr/bin/env bash
# home-state-doors — the two state doors resolve through one resolver (P-0131: the test ran in no gate).
gate home-state-doors "the two state doors have one resolver" \
     bash "$ROOT/bin/records/tests/test_home_state_doors.sh"
