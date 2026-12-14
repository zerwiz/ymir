#!/usr/bin/env bash
# freshness-ward — 2026-12-14 (plan 426): every repeating duty declares its interval, and a stale one is named.
# A stamp past its interval is STALE, no stamp is NEVER, a stamp inside it is quiet; a removed safe row reads STALE
# within one interval; the derive keeps a declared mend; the trouble panel carries it as one row.
gate freshness-ward "a stale or never-run duty is named with its age, interval and door; the clock owns the safe ones" \
     bash "$ROOT/bin/ward/tests/test_freshness.sh"
