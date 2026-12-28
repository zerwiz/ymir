## smidja · unversioned · 2026-12-28 — the factory-docs mapping has its test and the claims match the diff

### Why

The second judge on PR #1325 asked for a test for the `docs/factory/*` → `smidja` mapping in `fixes-guard`, named in the
2026-12-28 fix note, and for the spec and notes to stop claiming no existing file changed while `fixes-guard.sh` is edited.

### Files

- `bin/gates/tests/test_fixes_regate.sh` — case 5: a `smidja` fix note covers a `docs/factory/*` change.
- `docs/factory/specs/9c81b59f_road-proof-document.md`, `docs/factory/notes/9c81b59f_road-proof-document.md` — say that
  `bin/gates/guards/fixes-guard.sh` is modified to map `docs/factory/*` to `smidja`.
- `docs/fixes/smidja/unversioned-2026-12-28-the-factory-proof-note-and-map.md` — names the new test.

## CHANGE LOG

- **2026-12-28** — smidja: add the mapping test and correct the record's claims about modified files.
