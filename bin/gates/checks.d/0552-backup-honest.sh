#!/usr/bin/env bash
# backup-honest — the snapshot lives on the state shelf and never touches the home index or history.
gate backup-honest "the backup writes only the state shelf and never stages or commits in the home" \
     bash "$ROOT/systems/skirnir/tests/test_backup_honest.sh"
