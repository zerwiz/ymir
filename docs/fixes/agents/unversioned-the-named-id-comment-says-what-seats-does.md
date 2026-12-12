## agents · unversioned · 2026-12-13 — the named-id comment says what seats() does

### Why
The comment above judge()'s claim_line() check said *seats() filters named ids too*, and that is false: seats() prints a
named id straight through, unfiltered — passing a name is what bypasses the filter. A comment that describes a filter
which does not exist teaches the next reader the wrong road, so it now says what the code does. No code changed; this
note is the rework of pull request 1131, and it records this push range as fixes-guard asks. The note it corrects is
`unversioned-the-named-id-road-asks-whether-the-line-is-a-claim.md`, which still owns the fix itself.

### Files
- `bin/agents/eindri-liveness.sh` (comment only)

### Proof

- `bash bin/agents/tests/test_liveness_sweep_closed.sh` — 20 ok, 0 failed, unchanged by a comment.
- `bash bin/gates/guards/fixes-guard.sh --check` — the record speaks to the change.

## CHANGE LOG

- **2026-12-13** — written with the rework of pull request 1131, at the judge's single item: the comment on the
  named-id road named a filter that seats() does not have.
