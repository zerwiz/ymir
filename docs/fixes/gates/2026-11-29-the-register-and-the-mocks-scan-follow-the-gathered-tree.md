# The register and the mocks scan follow the gathered tree

**Date:** 2026-11-29 · **Component:** gates

## What was wrong

The whole-tree gate on the gathered batch was red on three rows: `mocks-vocabulary`, `compliance` and
`capability`. The capability register still listed 35 folders after the business desk added `bin/business/`.
The mocks scan read two real words as placeholders: an agent engine's toolset named `todo` in the business
desk's toolset table, and the words `forwarding stub` in the bin index's state vocabulary. The compliance
row failed on the same mocks finding.

## What changed

- `.agents/assets/agents/capabilities.md` and its fragments are regenerated with `bin/gates/capabilities.sh`.
- `mocks-scan.sh` excuses those two lines by file and by phrase, and documents each excuse.

## Tests

`bash .agents/tests/mocks-scan.test.sh`: every row passes, including the narrow-excuse probes and the shipped tree.

## CHANGE LOG

- 2026-11-29 — written.
