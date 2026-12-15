#!/usr/bin/env bash
# digest.sh — the day's alarms in one report, one wake (plan 430). The work is in digest.py.
#   bin/notify/digest.sh [post | print | count [--since HOURS]]
# Exit: 0 · 1 the wake was not delivered · 2 usage.
exec python3 "$(dirname "${BASH_SOURCE[0]}")/digest.py" "$@"
