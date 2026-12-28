## smidja · unversioned · 2026-12-28 — the factory proof note covered by a gate that knows docs/factory

### Why

The judge on PR #1325 found the factory proof's fix note (`docs/fixes/smidja/unversioned-2026-12-10-the-proof-names-the-road.md`)
covered no path the change touched: `fixes-guard` mapped `.agents/skills/smidja-factory/*` to `smidja` but not `docs/factory/*`.
The same review asked for the spec's CHANGE LOG rule to match RULES/06 and for a wrong insertion count in the notes to go.

### Files

- `bin/gates/guards/fixes-guard.sh` — `docs/factory/*` now maps to the `smidja` component, so a factory-docs change is covered
  by a `smidja` fix note.
- `docs/factory/specs/9c81b59f_road-proof-document.md` — requires the `## CHANGE LOG` section RULES/06 requires.
- `docs/factory/notes/9c81b59f_road-proof-document.md` — the stale insertion count is dropped.
- `bin/gates/tests/test_fixes_regate.sh` — case 5 proves a `smidja` note covers `docs/factory/*`.

## CHANGE LOG

- **2026-12-28** — smidja: answer the PR #1325 judge on the factory proof (fixes-guard mapping, spec rule, note count).
