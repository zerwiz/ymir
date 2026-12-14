#!/usr/bin/env bash
# todo.sh — the operator's to-do, one file behind one door. The ONE door the house writes it through.
#
#   todo.sh add "<what>" [--lane Inbox|Today|"This week"|Waiting|Someday|Done] [--due YYYY-MM-DD]
#                        [--owner WHO] [--priority P] [--source S] [--note TEXT] [--key K] [--json]
#   todo.sh list [--lane L] [--json]
#   todo.sh move <id|words> <lane>
#   todo.sh remove <id|words>
#   todo.sh flush | status
#
# The logic lives in bin/records/todo_file.py (read its head).
set -u
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/todo_file.py" "$@"
