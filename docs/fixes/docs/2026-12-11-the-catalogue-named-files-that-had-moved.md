# Docs: the feature catalogue names only paths that exist

**Cause.** Files moved (Snotra and Skirnir into `services/`, six apps and Gimlé into their own repositories) and the
catalogue entries and feature pages kept the old paths. Two things let it pass. The claims checker did not read
`systems/`, brace lists, links or a path followed by arguments. And `guards.sh` reports a `docs-claims-guard` failure
as `INHERITED` when a push did not touch the page, so CI stayed green.

**Fix.**

- Every entry and page names the path as it is now; a file in another repository is written `owner/repo:path`.
- Gladsheim's row and page say *partly built*: the door exists.
- Rows 06-008 and 06-009 say they are merged into 05-006 and 05-007. Nothing was deleted.
- The checker is Python behind its old shell door, and reads `docs/features/` strictly.
- `bin/gates/checks.d/0580-readme-claims.sh` checks the whole catalogue in CI, so the finding cannot be inherited away.

**Proof.** `bash bin/gates/checks/readme-claims.sh --catalogue` and `python3 bin/gates/tests/test_readme_claims.py`
(a planted missing path fails in each form).

**Not covered.** Paths inside code fences are not read, and neither are command verbs. `RULES/` and the agent files
are read as before; the strict reading finds old paths there that this change leaves alone.
