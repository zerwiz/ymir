#!/usr/bin/env bash
# loop-scan — repeated work in past sessions and errands is proposed as a room, filed only through home-sync (plan 259 §15.8).
gate loop-scan "the loops scan finds work done by hand again and again and proposes it as a room with its evidence" \
     bash "$ROOT/bin/records/tests/test_loop_scan.sh"
