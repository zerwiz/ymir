# collab · 2026-12-14 — a dry-run letter is not owed

## Files
- `bin/collab/letter.sh`: `--dry-run` renders into a temporary folder, not onto the home's letter shelf
- `bin/collab/tests/test_collab.sh`: the render proof runs against a temporary home and checks the shelf stays empty

## Why
The test ran `letter.sh --dry-run` without its own home. Each run left a dated fixture letter in the real
`state/collab/letters/`, and comms listed it as a letter owed.

## What changed
A dry run still renders and prints the path. The path is temporary.

## Proof
`bash bin/collab/tests/test_collab.sh` → `a dry run leaves nothing on the owed shelf`. One other check in that file
(`test_kit.py`) fails before and after this change.

## CHANGE LOG
- **2026-12-14** — Written with the change (errand `comms-triage`).
