## agents · unversioned · 2026-12-11 — an errand close names its PR, and the PR is its evidence

### Why
The arm's errand close failed its claim step every time (plan 410). `ymir_errand close` ran `eindri-acclaim.sh <id> --terminal done --line <note>` and nothing more. A line with no pull request ended rc 3 (a shipping errand cannot acclaim done without its PR); a line with one but no `--evidence` ended rc 5, unproven (the Veil: evidence or no done). So a close never recorded `done`, and the errand's seat was stopped over a missing record. The MCP door was worse: its `close` called `seats.sh close`, which closes a bare pane and never reaches the acclaim.

### Files
- `bin/agents/eindri-acclaim.sh`
- `.pi/extensions/eindri.ts`, `bin/mcp/ymir-mcp.py`, `.agents/harness/opencode/plugins/ymir-tools.ts`, `.agents/harness/codex/tools.mjs`
- `bin/agents/tests/test_acclaim_pr_close.py`
- `bin/gates/checks.d/9311-close-names-its-pr.sh`
- `docs/fixes/agents/unversioned-an-errand-close-names-its-pr-and-the-pr-is-its-evidence.md`

### What
`eindri-acclaim.sh` takes `--pr <url>|auto`. The PR goes into the line (the review spine reads it there), and with no `--evidence` given it is the evidence: `gh pr view` must find it OPEN or MERGED, and the shelf files that answer. A closed, unmerged PR or one `gh` cannot find proves nothing (unproven, rc 5). `--pr auto` looks for a PR url already in the line first, and only then for the PR of the errand's branch; none found still refuses with rc 3, as before. A close that names a PR but no words files a record from the PR alone. All four closers (pi, MCP, opencode, codex) pass `--pr` (the given `pr`, else `auto`) on a done close; the MCP close now goes through `eindri-acclaim.sh` and `eindri-control.sh exit`, like the others, and gains a `pr` argument. Failed and needs-decision closes need no PR and are unchanged.

### Verified
`python3 bin/agents/tests/test_acclaim_pr_close.py` runs the real door against a fake `gh`: the old close is still refused (rc 3); `--pr <url>` records done with the PR in the line, the PR as filed evidence and the record; `--pr auto` finds the branch's PR; `--pr auto` keeps a PR url already in the line (it used to clear it, so the close ended unproven, rc 5); a PR alone files a record; a closed or unfound PR is unproven (rc 5); `auto` with no PR on the branch refuses (rc 3); a failed close records failed; and each of the four closers passes `--pr`. The existing `test_acclaim_evidence.sh` is unchanged.

## CHANGE LOG

- **2026-12-11** — opened (errand checks-that-lie, plan 410).
- **2026-12-11** — rework (errand checks-that-lie, judge of #1052). `--pr auto` takes a PR url already in the line as the PR, instead of clearing it and ending the close unproven; a test case proves it. Source: PR #1052 review, item 3.
