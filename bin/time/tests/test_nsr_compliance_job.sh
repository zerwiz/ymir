#!/usr/bin/env bash
# test_nsr_compliance_job.sh — plan 444 (P-0150): the nightly NSR compliance job runs clean on main.
# It used to fail check_platform on two test scripts whose `kill -9` lacked a `# kill:` reason.
# Usage: test_nsr_compliance_job.sh      Exit: 0 pass · 1 fail.
set -u
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
unset BROKK_ROOT_OVERRIDE BROKK_STATE_OVERRIDE BROKK_CONFIG_OVERRIDE BROKK_DATA_OVERRIDE BROKK_HOME
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/home/state" "$T/home/config" "$T/state"
out="$(YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" BROKK_STATE_OVERRIDE="$T/state" BROKK_HOME="$T/home" HOME="$T/home" timeout 90 bash "$ROOT/bin/time/nornir-job-nsr-compliance.sh" 2>&1)"; rc=$?
fail=0; ok() { printf '  ok   %s\n' "$1"; }; no() { printf '  FAIL %s\n' "$1"; fail=1; }
[ "$rc" = 0 ] && ok "the NSR compliance job exits 0" || no "the NSR compliance job exits 0 (rc=$rc): $out"
grep -q '^nsr-compliance: gates=5 passed=5 failed=0$' <<<"$out" && ok "all five NSR gates pass" || no "all five NSR gates pass: $out"
exit $fail
