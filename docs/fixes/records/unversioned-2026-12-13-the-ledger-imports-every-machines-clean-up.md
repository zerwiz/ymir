## records · unversioned · 2026-12-13 — the ledger imports every machine's clean-up, filed where each copy now lives

### Why
The clean-up worker's final manifests covered three machines. A row whose copy was deleted because GitHub holds all
of it carries prose in `went_to`, not a path (the first importer made a copy row named after that prose); rows moved
off another machine are named `<machine>:<name>`; and the newer logs write the destination inline in the reason
(`… -> /path (rsync -c verified)`), where the first log put it on its own line.

### What
`projects.sh import`: a `went_to` that is not a path becomes a `deleted` history event, never a copy; `<machine>:<name>`
keeps its origin in `archived_from`; an inline destination is read as well as one on its own line; a new
`--archive-on <machine>` files moved copies in the ledger of the machine whose drive holds them, while the events stay
in `--machine`'s history; a re-import updates rows in place, and a copy row with a path that is not absolute is
dropped. `projects.sh where <name>` finds an unregistered project by its folder's name, here or where it came from.

### Files
- `bin/records/project_copies.py`, `tests/test_project_ledger.sh`
- `docs/fixes/records/unversioned-2026-12-13-the-ledger-imports-every-machines-clean-up.md`

### Verified
`bash tests/test_project_ledger.sh`: 68 passed, 0 failed. Live: the final manifest and three logs imported (the
drive's machine: 1 added, 144 updated, 143 events; two other machines: 6 and 2 events, their 6 moved copies filed on
the drive's machine); the one prose-named row is gone.

## CHANGE LOG

- **2026-12-13** — opened.
