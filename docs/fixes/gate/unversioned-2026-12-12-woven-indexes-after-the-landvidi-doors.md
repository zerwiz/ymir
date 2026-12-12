## gate · unversioned · 2026-12-12 — the woven indexes, after the doors for Landviði's apps

### Why

The pre-commit weave rewrites `bin/*/INDEX.md` from the tree. The change that gave Landviði's Decisions, Reviews and
Plans apps their doors (`docs/fixes/hlidskjalf/unversioned-2026-12-12-the-doors-for-decisions-reviews-and-plans.md`)
added a test and new callers, so four indexes moved and were left out of that commit.

### What changed

`bin/agents/INDEX.md`, `bin/forge/INDEX.md`, `bin/gates/INDEX.md`, `bin/seat/INDEX.md`: rewritten from the tree (row
counts, callers and line counts). Nothing was written by hand.
