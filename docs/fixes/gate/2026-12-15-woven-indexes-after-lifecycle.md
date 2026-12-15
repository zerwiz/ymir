## gate · 2026-12-15 — regenerate the woven indexes for plan 438

### Why

The plan-438 lifecycle, Níðhöggr and reply changes added gates, tests and doors whose rows are woven into the
capability and folder indexes. The indexes are regenerated so the registers gate stays green.

### Files

- `.agents/assets/agents/capabilities/engine.md`
- `.agents/assets/agents/capabilities/forge.md`
- `.agents/assets/agents/capabilities/gates.md`
- `.agents/assets/agents/capabilities/seat.md`
- `.agents/assets/agents/capabilities/ward.md`
- `bin/*/INDEX.md`

### Test

`bash bin/gates/guards/registers-guard.sh` and `bash bin/gates/guards/weave-guard.sh` in CI.
