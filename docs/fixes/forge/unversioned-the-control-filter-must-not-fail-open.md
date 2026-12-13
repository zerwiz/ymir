## forge · unversioned · 2026-12-13 — the negative-control filter must not fail open

### Why
The first shape of the control filter in `bin/forge/judge-merge.sh` spared every line that named
`main`, `origin/main` or `base` unless it also named the head. A judge's report is prose, so ordinary
head descriptions escaped it — `the suite on the branch rebased on main: 2 failed`, `merged with main
and ran the gates: 3 failed`, `after a fresh fetch from origin/main: 1 failed` — and so did raw runner
lines that plan 387 says always beat the verdict: `not ok 4 - rebases on the base cleanly` and
`result: RED — conflicts with main, 2 failing`. An APPROVE over a red head could therefore merge.

The scan now spares a line only when it carries an **explicit** control phrasing (against/on the
base's code, or a negative control), and never when:

- the line is itself a runner's verdict — `FAIL`, `not ok`, `✖`, `result: FAIL|RED` — which is checked
  before the control, so it always voids;
- the line names the head or the branch, or says something was rebased, merged or fetched.

This is the record for the rework the judge of #1139 asked for; the fix itself is described in
`docs/fixes/forge/unversioned-a-failure-measured-against-main-is-a-control-not-a-red.md`.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`

### Proof

- `bin/forge/tests/test_judge_merge.sh` gains one case per escaping line above (five), each asserting
  the void still fires and nothing merges; the two cases from the first shape still pass.
- The suite is **111 passed, 0 failed** (`bash bin/forge/tests/test_judge_merge.sh`); on the code
  before this rework each of the five new cases prints `the void failed open on: …`.

## CHANGE LOG

- **2026-12-13** — written with the rework, after the judge of #1139 found the filter failing open.
