## records · unversioned · 2026-12-13 — the ledger imports the full clean-up manifest

### Why
The clean-up worker's CodeP archive manifest gained three columns while it ran (`pr`, `merged`, `went_to`), and it
lists folders that were never git repositories (`no-git`). The first importer joined the folder name to the
manifest's directory and read `no-git` as a commit date.

### What
`projects.sh import` takes the archive path from `went_to` when it is there, records `pr` and `merged` (a `-` is no
value), marks a non-git folder `no_git: true` with no last commit. The schema's `$defs.copy` gains `pr`, `merged`,
`no_git` and `rescued`.

### Files
- `bin/records/project_copies.py`, `config/projects.schema.json`, `tests/test_project_ledger.sh`
- `docs/fixes/records/unversioned-2026-12-13-the-ledger-imports-the-full-clean-up-manifest.md`

### Verified
`bash tests/test_project_ledger.sh`: 62 passed, 0 failed (a manifest row with `went_to` and a `no-git` row).

## CHANGE LOG

- **2026-12-13** — opened.
