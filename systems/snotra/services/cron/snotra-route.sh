#!/usr/bin/env bash
# snotra-route.sh — the action router: from transcription to action across channels.
#
#   snotra-route.sh run     <meeting-dir>   route all items to configured channels
#   snotra-route.sh dry-run <meeting-dir>   what would be routed — no writes
#   snotra-route.sh status  <meeting-dir>   one row per item type
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)/bin/gates/loud-stop.sh" "snotra-route.sh" snotra  # plan 389: a stop says where
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../" && pwd)"
exec python3 "$ROOT/systems/snotra/services/cron/snotra-route.py" "$@"
