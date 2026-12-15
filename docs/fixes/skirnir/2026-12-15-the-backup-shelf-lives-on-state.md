**Component:** skirnir (`systems/skirnir/services/backup.sh`, `systems/skirnir/services/smoke.sh`)

**What changed:** the nightly ledger snapshot writes to `$YMIR_HOME/state/saves/assistant/<seat>/<date>/` (the state shelf) instead of `hodd/saves/assistant/`, and never stages or commits in the home; `--commit`/`--push` are accepted for old callers and say plainly that the state shelf is outside the record. The smoke check looks at the state path.

**Why:** plan 442 item 3 retires the identity-save shelf from the record (P-0197).

**Tests:** `systems/skirnir/tests/test_backup_honest.sh`.

**Source:** plan 442; P-0197.
