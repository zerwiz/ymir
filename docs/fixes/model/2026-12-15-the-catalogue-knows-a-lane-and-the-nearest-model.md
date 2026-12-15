## model · unversioned · 2026-12-15 — the catalogue knows a lane's state and names the nearest listed model

### Why
Both online lanes were capped at once and every worker died at start (P-0005), and a room asked
for `anthropic/claude-sonnet-5-5`, which the catalogue door reported as missing (P-0101). The
catalogue was a list only: it had no lane state a dispatcher could read, and its refusal named no
alternative. Now `bin/model/catalog.sh` records per-lane state (`up`, `capped` with a reset time,
`absent`, `signed-in-as`), reads a cap from a refusal text and parses the reset time, and its
`--require` / `--has` refusals name the nearest listed model. Claude model spellings allowed by
the allow-list are recognised as listed rather than refused as absent from pi's catalogue.

### Files
- `bin/model/catalog.sh`
- `bin/gates/tests/test_catalog_names.sh`
- `bin/gates/checks.d/0335-catalog-names.sh`
- `docs/features/capped-lanes-hold-the-errand.md`

### Test
`bash bin/model/catalog.sh --lane-set claude capped --until 2030-01-01T00:00:00Z --detail test && ! bin/model/catalog.sh --lane-open claude`
and `bash bin/gates/tests/test_catalog_names.sh`
