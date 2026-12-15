#!/usr/bin/env bash
# home-clock-hold — a held home clock names its cause, threshold and path, and tells the arm once.
gate home-clock-hold "the home clock names the held cause and path in the head and tells the arm once" \
     bash "$ROOT/bin/vault/tests/test_clock_hold_guard.sh"
