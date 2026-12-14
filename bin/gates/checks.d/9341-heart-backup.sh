#!/usr/bin/env bash
# heart-backup — off until enabled, hard-linked nights, a restore that is checked (plan 413).
heart_backup_check() { bash "$ROOT/bin/time/tests/test_heart_backup.sh"; }
gate heart-backup "the nightly backup is off until enabled, and a restore of it is proven" heart_backup_check
