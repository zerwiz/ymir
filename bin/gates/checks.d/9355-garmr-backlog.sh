#!/usr/bin/env bash
# garmr-backlog — a backlog is judged quietly; only a new finding alerts.
gate garmr-backlog "a backlog is judged quietly; a new finding alerts" \
     python3 "$ROOT/tests/test_garmr_brain_backlog.py"
