#!/usr/bin/env bash
# cron-run-job.sh — run one Nornir row in a login shell, on the tree the scheduler was started from.
#
# WHY (2026-12-12): Nornir runs each row with `bash -lc` so a job finds the tools a person's shell finds (mise,
# bun, ~/.local/bin). A login shell reads ~/.profile, and the heart's profile exported
# `BROKK_ROOT_OVERRIDE=$HOME/ymir` and `BROKK_HOME=$HOME/ymir` (written by hand on 2026-11-06, before the pin).
# So the profile won over the scheduler: every row the heart's clock ran judged the WORKING TREE `~/ymir` — a
# stale errand branch — not the pin. `nornir-job-nsr-compliance.sh` failed `check_platform` there every night on a
# file main had fixed six days earlier. The scheduler's own root, home, state and config are re-asserted AFTER the
# profile, so a row always runs the tree its clock runs.
#
# Usage: cron-run-job.sh <home> <state> <config> <root> <command line>
# Exit: the row's own exit code · 2 usage.
case "${1-}" in -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
[ "$#" -ge 5 ] || { printf 'usage: cron-run-job.sh <home> <state> <config> <root> <command line>\n' >&2; exit 2; }
# shellcheck disable=SC2016  # the inner script is single-quoted on purpose: it expands in the login shell
exec bash -lc '
  export BROKK_HOME="$1" BROKK_STATE_OVERRIDE="$2" BROKK_CONFIG_OVERRIDE="$3" BROKK_ROOT_OVERRIDE="$4"
  cd "$1" 2>/dev/null || true
  eval "$5"
' _ "$1" "$2" "$3" "$4" "$5"
