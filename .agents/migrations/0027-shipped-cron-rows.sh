#!/usr/bin/env bash
# 0027-shipped-cron-rows — an existing home gets every shipped job its schedule lacks (2026-12-14, P-0059).
#
# The home's config/cron.yaml replaces the shipped schedule whole, so a row added to the example reached fresh
# installs only: 24 built jobs ran nowhere. bin/time/cron-rows.sh appends what is missing. It never edits or removes
# a line, leaves a commented-out row alone, and respects `# declined: <command> — <why>`. The ward
# bin/gates/guards/cron-guard.sh holds the same law for every row shipped after this one.
# Exit 0 done · 3 deferred (no schedule in this home yet).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
[ -r "$ROOT/bin/vault/hoard-lib.sh" ] && . "$ROOT/bin/vault/hoard-lib.sh"
HOME_DIR="${YMIR_HOME:-}"
[ -n "$HOME_DIR" ] || ymir_home_root HOME_DIR 2>/dev/null || HOME_DIR=""
CRON="${HOME_DIR:+$HOME_DIR/config/cron.yaml}"
[ -n "$CRON" ] && [ -f "$CRON" ] || { printf '0027-shipped-cron-rows: no schedule in this home — deferred\n'; exit 3; }
YMIR_CRON_FILE="$CRON" exec bash "$ROOT/bin/time/cron-rows.sh" seat
