#!/usr/bin/env bash
# context-gauge.sh — how much a seat loads before it reads its task, and whether that is right (plan 358).
# card:
#   id: context-gauge
#   does: measure what an agent loads at start, per source, against a budget for its kind
#   when: context bloat; how much context; too many MCP servers; start-up tokens
#   run: bin/records/context-gauge.sh --kind coder --dir <project>
#   effect: read
#   reason: the context door reads only a live session; nothing judged what a seat loads at start
# end card
#
#   context-gauge.sh [--kind helm|coder|judge|scout] [--dir <project>] [--brief <file>] [--json]
# Exit: 0 within budget · 1 bloat or too little · 2 usage
exec python3 "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/context_gauge.py" "$@"
