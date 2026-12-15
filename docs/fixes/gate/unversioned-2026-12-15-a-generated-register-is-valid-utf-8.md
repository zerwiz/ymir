## gate · unversioned · 2026-12-15 — a generated capability fragment is valid UTF-8

### Why
`bin/gates/capabilities.sh` exports `LC_ALL=C` (for reproducible collation) and then cut each door's job line
with `cut -c1-72` — which under the C locale counts BYTES. A header with a multibyte character (an em dash) at
byte 72 was split in the middle, so the regenerated `.agents/assets/agents/capabilities/gates.md` carried invalid
UTF-8, and `lessons-guard` (which decodes the branch diff) crashed with `UnicodeDecodeError` on it.

### What changed
- `bin/gates/capabilities.sh`: `cut -b1-72 | iconv -c -f UTF-8 -t UTF-8` — 72 bytes, then the incomplete tail is
  dropped, so the row is always valid UTF-8 whatever the locale. The register was regenerated.
- `bin/gates/tests/test_capability_cards.sh`: asserts every generated fragment decodes as UTF-8.

### Files
- `bin/gates/capabilities.sh`
- `bin/gates/tests/test_capability_cards.sh`
- `.agents/assets/agents/capabilities/*.md` (regenerated)

### Proving it
`bash bin/agents/build-nice.sh -- bash bin/gates/tests/test_capability_cards.sh` and
`bash bin/gates/capabilities.sh --check`.

## CHANGE LOG

- 2026-12-15 — Sindri (errand fix-plan-436): found while regenerating the register for the plan's new doors.
