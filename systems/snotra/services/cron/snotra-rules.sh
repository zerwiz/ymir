#!/usr/bin/env bash
# snotra-rules.sh — the rules engine for per-board, per-project, per-company handling.
#
#   snotra-rules.sh load    <company> <board> [--project <project>]   effective rules
#   snotra-rules.sh check   <company>                                  validate rules files
#   snotra-rules.sh defaults                                           house defaults
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)/bin/gates/loud-stop.sh" "snotra-rules.sh" snotra  # plan 389: a stop says where
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../" && pwd)"
exec python3 "$ROOT/systems/snotra/services/cron/snotra-rules.py" "$@"
