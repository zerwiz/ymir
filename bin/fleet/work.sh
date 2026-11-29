#!/usr/bin/env bash
# work.sh — `ymir work`: the one door to the work road (plan 365). The engine is work.py.

# card:
#   id: work-road
#   does: turn an ask into a labelled issue and see the work queue and models
#   when: send an ask into the work road; which model does the work
#   run: bin/fleet/work.sh send "<ask>"
#   effect: write, network
#   test: tests/test_work_road.py
# end card
exec python3 "$(dirname "${BASH_SOURCE[0]}")/work.py" "$@"
