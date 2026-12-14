## records · unversioned · 2026-12-13 — the woven indexes, current after the fleet board's rebase

### Why
The fleet board's branch (plan 419 parts 6-8) was rebased onto a newer main. The commit hook re-wove the generated
registers from the rebased tree: new scripts, caller counts and line counts, from this branch and from main alike.

### What changed
Only generated files: `bin/*/INDEX.md` and `.agents/assets/agents/capabilities/*.md`, as the weave writes them. No
hand-written line changed.

### Test
`git status` is clean after the hook's weave; the weave run again changes nothing.

### Files
- `bin/INDEX.md`, `bin/agents/INDEX.md`, `bin/forge/INDEX.md`, `bin/gates/INDEX.md`, `bin/seat/INDEX.md`,
  `bin/time/INDEX.md`, `bin/vault/INDEX.md`, `bin/ward/INDEX.md`
- `.agents/assets/agents/capabilities/forge.md`, `.agents/assets/agents/capabilities/seat.md`
