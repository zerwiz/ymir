#!/usr/bin/env bash
# a-name-is-not-an-errand — `eindri-seat.sh list` answers with the seats and raises no worker; a name with no task
# is refused, and a real errand still reaches the door (2026-12-09).
#
# The word guard exists because the helm once ran `bin/agents/eindri-seat.sh list` meaning "show me the seats":
# `list` is the NAME argument, so the door seated a pi worker with an empty brief. The test pins both halves and
# the door it must not break — a name WITH a task seats exactly as before.
gate a-name-is-not-an-errand "eindri-seat.sh answers 'list' with the seats and refuses a name that carries no task" \
     bash "$ROOT/tests/test_eindri_seat_refuses_a_word.sh"
