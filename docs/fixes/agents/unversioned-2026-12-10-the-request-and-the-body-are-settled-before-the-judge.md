## agents · unversioned · 2026-12-10 — the request is filed and the PR body judged before the judge sits

The two commonest non-code rework items of 2026-12-10:

- "the request brief is missing" (#1021, #1023, #1032, #1033, #1035), filed by hand by the heart each time;
- a PR body that the identity ward refused (#1023, #1025, #1029), which turned CI red after the worker had left.

### What changed

- `bin/agents/eindri-review-spawn.sh`: when no request brief was filed, the spine files the PR's own title and body as
  the request, says so at its top, and ships it to the home. A filed brief is never overwritten;
  `YMIR_REVIEW_FILE_BRIEF=off` keeps the old behaviour.
- `bin/agents/eindri-acclaim.sh`: a worker's done act runs `pr-identity-guard.sh <pr>` on the PR it names. A refusal makes
  the act unproven, with the ward's own line and the command that edits the body.
  - `VEIL_PR_IDENTITY=off` skips the check, and `VEIL_PR_IDENTITY_DOOR` names a stand-in.
  - `GH_REPO` is passed from the URL, and an unread pull request is `not checked`, never clean (judge of #1039,
    2026-12-11). The ward was called with the number alone in the worker's own clone, so it answered for the
    same-numbered pull request of THAT repository — or read an empty body for one that did not exist — and the shelf
    said "clean" about a body it never read. `bin/gates/guards/pr-identity-guard.sh` now takes `GH_REPO=<owner>/<repo>`
    as `-R`, reads the pull request ONCE, and answers exit 3 (not checked, with the reason) when gh cannot read it.

### Proof

- `tests/test_review_spawn_data_home.sh`: 15 passed. New: a missing brief is filed from the PR body and says so; a filed
  brief is never overwritten. The new cases fail on main.
- `bin/agents/tests/test_acclaim_evidence.sh`: 22 passed. New: a refused body is unproven and carries the ward's line;
  a clean body is done; the ward is told `GH_REPO` from the PR URL with the number; a ward that could not read the body
  leaves `not checked`, never clean, with its own reason on the shelf.
- `bin/gates/tests/test_pr_identity.sh`: all cases behaved. New (local mode, a stand-in gh): a readable pull request is
  judged clean; `GH_REPO` reaches gh as `-R acme/widget`; a pull request gh cannot read exits 3 and is never reported
  clean.
- `test_sender_direct.sh`, `test_report_struct.sh`, `test_acclaim_decision.sh` and `test_acclaim_record.sh` still pass.
- `tests/test_acclaim_well.sh` fails the same two cases on unchanged code.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Fix all problems".
- 2026-12-11 — forseti (rework errand `rework-1039-3d23ef9`): the ward is told which repository the number names, and an
  unread pull request is `not checked`. Source: the judge of #1039, item 2.
