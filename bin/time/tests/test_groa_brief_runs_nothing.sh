#!/usr/bin/env bash
# test_groa_brief_runs_nothing.sh — writing the update job's brief runs no command (2026-12-13).
# The brief is an unquoted heredoc (it carries the machine's facts), so a bare backtick in it was a command
# substitution: every run, --dry included, executed desktop-verify, desktop-main-guard, main-tree.sh and
# bin/host/omarchy-install.sh, and pasted their output into the brief.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
JOB="$ROOT/bin/time/nornir-job-groa-update.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }

# 1 · static: inside every unquoted heredoc, no bare backtick and no $( other than the generated date
bad="$(awk '
  /<<EOF$/ { inside=1; next }
  inside && /^EOF$/ { inside=0; next }
  inside {
    line=$0; gsub(/\\`/, "", line); gsub(/\$\(date [^)]*\)/, "", line)
    if (line ~ /`/ || line ~ /\$\(/) print NR": "$0
  }' "$JOB")"
[ -z "$bad" ] && ok 'no unquoted heredoc in the job substitutes a command' || no "a heredoc runs a command: $bad"

# 2 · live: a dry run writes the brief with the commands as text, and nothing is "not found"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
err="$(cd "$ROOT" && YMIR_STATE_DIR="$T" YMIR_UPDATE_MODEL=none timeout 120 bash "$JOB" --dry 2>&1 >/dev/null)"
brief="$T/groa-update.brief.md"
if [ -r "$brief" ] && grep -qF '`bash bin/host/omarchy-install.sh`' "$brief"; then ok 'the brief names the installer as text'
else no "the brief does not carry the installer as text"; fi
printf '%s' "$err" | grep -q 'command not found' && no "the dry run tried to run text: $err" || ok 'the dry run runs no text as a command'

[ "$fail" = 0 ] && echo "test_groa_brief_runs_nothing: PASS" || echo "test_groa_brief_runs_nothing: FAIL"
exit "$fail"
