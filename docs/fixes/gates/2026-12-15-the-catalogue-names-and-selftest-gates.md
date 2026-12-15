## gates · unversioned · 2026-12-15 — a gate for the catalogue's model names and the harness selftest

### Why
The model names a seat's live configs carry were never checked against the catalogue, and the
harness one-shot forms were never smoke-tested. Two gates now run them: `catalog-names` scans the
live configs and fails on a name the catalogue lacks (naming the nearest listed model), and
`agent-run-selftest` runs every harness one-shot form against a stub binary.

### Files
- `bin/gates/checks.d/0335-catalog-names.sh`
- `bin/gates/checks.d/0336-agent-run-selftest.sh`
- `bin/gates/checks.d/0337-lane-hold.sh`

### Test
`bash bin/gates/tests/test_catalog_names.sh && bash bin/agents/agent-run.sh --selftest && bash bin/agents/tests/test_lane_hold.sh`
