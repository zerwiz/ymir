# A worker pushes its branch and merges its own clean pull request

**Date:** 2026-12-05 · **Component:** agents

## What was wrong

The fixed core told every worker to commit and *not* push, the worker permission profile denied every merge road, and
`pr-seal.sh` refused a worker's own PR by design. A finished pull request therefore waited for a hand that was often busy
elsewhere. The Allfather's words, 2026-12-05: *"we fix that. reviewers and pr workers need to be able to do that."*

## The change

- `bin/agents/pr-seal.sh own <n> --repo <r> --head <sha>` — the author's road. It is the judge's road with two checks
  added (the registry grant, and an `eindri/<errand>` branch of an errand this machine launched). It re-reads the gates at
  the instant of the merge, carves a Runes entry, and queues one wake line so the arm reviews what merged.
- `bin/forge/warden-policy.py author-merges <owner/repo>` — the grant: posture `direct-PR`, or `author_merge: true` on the
  registry row; `author_merge: false` refuses; an unlisted repository or an unreadable registry refuses (fails closed).
- The worker profile keeps every raw merge denied and `main` unpushable; the door is the only road, and it is not among the
  denials. Only its `$comment` changed. The judge profile is unchanged.
- The fixed core (`eindri-core.md`, `saga-head-core.md`), the delivery topic, RULES/08 (appended), the send-an-eindri
  runbook and the pr-seal feature page say the same thing. Batch errands still commit and do not push.

**Added 2026-12-06:** the door also requires the caller's checkout to stand on the PR's head branch. Without it any
worker could merge another errand's PR. This is a check in a script, not a credential fence, and the road asks for no
independent review before the merge.

## Proof

`bash bin/agents/tests/test_pr_seal_own.sh` — 23 checks against a fake `gh`: merges once on a direct-PR row with a green
gate; refuses on no grant, `author_merge: false`, a non-errand branch, an unknown errand, red, pending, draft, `hold`
label, a moved head, `.seal-hold` and a foreign login; the worker profile still denies every raw merge and does not deny
the door. `bash bin/forge/tests/test_judge_merge.sh` still passes (78 on the author's machine, 82 in the review's run) — the judge's road is unchanged.

## Not done here

No worker has merged a real PR through the door yet: that needs this change on the pin and a worker seated with it. No registry grant is made by this change: that is the operator's own edit, in the private home.
