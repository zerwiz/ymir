# Gate: a CHANGE LOG entry is a record, not a claim

**Cause.** The claims checker held every line of a page to the tree as it is now, and it read a `## CHANGE LOG`
entry the same way as the body. RULES/06 forbids rewriting an entry, so the only way to keep a page green after a
file moved was to rewrite the history — and this branch did exactly that in two places: the Health view's 2026-11-14
entry (`src/components/SoakHealth.tsx` → `apps/hlidskjalf/src/components/SoakHealth.tsx`) and Rödd's voice page's
2026-11-08 entry (`apps/rodd/*` → the app's own home). The judge on pull request 1049 found the first; the second is
the same fault, found by scanning every CHANGE LOG section the branch touched.

**Fix.**

- `bin/gates/checks/readme-claims.py` reads no path and no package inside a `## CHANGE LOG` section — any heading
  level, case-insensitive — and reads again from the next heading of the same or a higher level. The body above the
  log is still a claim and is still held to the tree.
- Both entries stand verbatim as `main` wrote them. The 2026-12-11 entry that records the move stays, because a new
  entry is how a document says what changed (RULES/06).
- The page `docs/features/the-claims-checker.md` says so, so a reader knows a log entry is history.

**Proof.** `python3 bin/gates/tests/test_readme_claims.py` — four new rows: an entry naming a moved path passes, the
body above the log still fails, a section after the log is read again, and a nested log ends with its parent section.
`bash bin/gates/checks/readme-claims.sh --catalogue` reads 1 796 claims with 0 missing.

**Not covered.** A waiver in `docs/README-claims.waived` is not needed for this and was not used: the rule is in the
checker, so every page gets it. Paths inside code fences are still not read, as before.
