#!/usr/bin/env bash
# merge-tier — generated registers never decide a tier, and a deletion is read by status, not line counts (plan 443).
gate merge-tier "merge-tier.py skips generated registers and reads deletions by file status (P-0177, P-0180)" \
     python3 "$ROOT/bin/forge/tests/test_merge_tier.py"
