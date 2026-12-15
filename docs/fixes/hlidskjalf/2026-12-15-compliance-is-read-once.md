# Hlidskjalf: the compliance gate is read once, not per poll (P-0169)

**2026-12-15 — plan 448 / P-0169.** After a pin flip `hlidskjalf-gate.service` started secret-guard hundreds of times
in a burst (claimed 182 % of a core): the Reviews board and the Checks panel each spawned the compliance check on their
own poll, with a 12 s kill on a check that took over a minute.

### What changed

- `apps/hlidskjalf/server/compliance.ts` (`createComplianceReader`) holds one answer for five minutes, shares an
  in-flight pass between concurrent callers, and parses the JSON once.
- `apps/hlidskjalf/server/index.ts` uses it for both `/api/reviews` and `/api/checks`, gives the check 120 s instead of
  killing it at 12 s, and lets `/api/checks` wait on the request timeout.
- The compliance check itself is ~7 s after the one-pass scans in `docs/fixes/gates/2026-12-15-secret-and-compliance-scans-read-once.md`.
- `apps/hlidskjalf/server/compliance.test.ts` proves one run answers callers inside the window, concurrent polls share
  one pass, a broken answer is empty rows, and the TTL/timeout are large enough. Gate:
  `bin/gates/checks.d/9377-hlidskjalf-compliance.sh`.

### Test

`bun test apps/hlidskjalf/server/compliance.test.ts` (4 passed); `node --test` runs it in CI's Node 24;
`bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh --json` exit 0.

### Files

`apps/hlidskjalf/server/compliance.ts`, `apps/hlidskjalf/server/compliance.test.ts`,
`apps/hlidskjalf/server/index.ts`, `.agents/skills/galdr-ymirsystem/assets/hlidskjalf-ui.md`,
`bin/gates/checks.d/9377-hlidskjalf-compliance.sh`
