#!/usr/bin/env bash
# herdr-names — one herdr name per agent (arm:, eindri:, review:, nornir:, shell), and a pi seat wears it (plan 460).
gate herdr-names "every launcher names its herdr pane and agent by the one grammar" \
     bash "$ROOT/bin/seat/tests/test_herdr_names.sh"
gate pi-seat-names "a pi seat's tab, pane and agent are all eindri:<name>" \
     bash "$ROOT/bin/pi/tests/test_pi_seat_names.sh"
