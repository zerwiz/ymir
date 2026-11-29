## records · unversioned · 2026-11-28 — one permissions file and its reader

### Why
Permissions and delivery policy lived in many files, and some in the public tree. A user had no one place to set them
and no way to ask why an agent may or may not do something.

### What changed
A schema, an example and a read-only reader for `<home>/config/permissions.yaml`, with safe defaults and a refusal for
any file it cannot judge. The review spawn takes the judge's harness, model and effort from it. Every other section is
reported as declared and not yet enforced. With no file, nothing changes.

### Files
- `config/permissions.schema.json`
- `config/permissions.yaml.example`
- `bin/records/permissions.py`
- `bin/records/permissions.sh`
- `bin/agents/eindri-review-spawn.sh`
- `bin/records/tests/test_permissions.sh`
- `docs/features/permission-settings.md`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
