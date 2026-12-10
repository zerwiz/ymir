## records · unversioned · 2026-12-10 — the session scanner branch carries main again

PR #1029 conflicted with main once #1021, #1025, #1030, #1033 and #1036 landed, and again after #1023 (with #1031). The only overlap was the generated
`INDEX.md` registers, which the repository's merge driver (`bin/records/regenerate-on-merge.sh`) rebuilt from the
merged tree. No hand resolution was needed.

### Proof

`git merge origin/main` finished with no unmerged path; `bash bin/gates/inventory.sh --check` and
`bash bin/gates/capabilities.sh --check` are clean on the merged tree (the capability register was regenerated: the merge left it one row stale), and the scanner's suite
(`src/ymir_runtime/tests/test_sessions_scan.py`) passes.

## CHANGE LOG

- 2026-12-10 — written by the heart's PR loop (forseti), merging main into PR #1029.
- 2026-12-10 — a second merge of main after #1023 landed; again only the INDEX registers overlapped, and both register checks
  are clean.
