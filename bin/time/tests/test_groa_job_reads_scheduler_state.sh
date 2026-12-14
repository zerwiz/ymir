#!/usr/bin/env bash
# test_groa_job_reads_scheduler_state.sh — the update job runs under Nornir's own environment (2026-12-14).
# Nornir's scheduler names the state as BROKK_STATE_OVERRIDE and sets neither YMIR_STATE_DIR nor
# XDG_STATE_HOME, so the job refused (exit 3) on every scheduled run. It must take the scheduler's state.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
JOB="$ROOT/bin/time/nornir-job-groa-update.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# 1 · only the scheduler's variable is set: the brief lands in that state
(cd "$ROOT" && env -u YMIR_STATE_DIR -u XDG_STATE_HOME BROKK_STATE_OVERRIDE="$T/s" YMIR_UPDATE_MODEL=none \
  timeout 120 bash "$JOB" --dry >/dev/null 2>&1); rc=$?
[ "$rc" != 3 ] && [ -r "$T/s/groa-update.brief.md" ] && ok 'the scheduler state is taken (brief written there)' \
  || no "the job refused or wrote elsewhere under the scheduler's environment (rc=$rc)"

# 2 · nothing named: it still refuses rather than guessing
(cd "$ROOT" && env -u YMIR_STATE_DIR -u XDG_STATE_HOME -u BROKK_STATE_OVERRIDE timeout 60 bash "$JOB" --dry >/dev/null 2>&1); rc=$?
[ "$rc" = 3 ] && ok 'no state named: refuses (exit 3)' || no "no state named should exit 3, got $rc"

[ "$fail" = 0 ] && echo "test_groa_job_reads_scheduler_state: PASS" || echo "test_groa_job_reads_scheduler_state: FAIL"
exit "$fail"
