# A record-only rework could never clear

**Date:** 2026-12-04 · **Component:** forge (judge-merge) and agents (the review spine)

## What was wrong

Pull request #996 was judged **NEEDS-REWORK on one item only**, and that item lived in the pull request **body** — a
harness signature, `Built with Cloudroom`, that RULES/53 refuses and that no ward knows to look for. The judge said
in as many words that the code was sound and it would merge it.

The body was edited. Nothing merged, and **nothing ever would**: an edit to a body makes no commit, so the head did
not move, and two doors each refused for their own reason.

- **The review spine** answered `this head already has a judge — one head, one judge`. A judgement is earned per head,
  and a record-only fix does not produce a new head.
- **`judge-merge`** answered `already settled for <head>`: it had written `state/.reviewed/<review>.<head>.acted` when it
  acted on the NEEDS-REWORK, and that marker says the head is finished business forever.

So a judge's ruling that could be satisfied without touching the code could never be satisfied at all. The work was
done and the door was shut.

## How it was measured

    bin/forge/judge-merge.sh sweep --dry-run
    judge-merge: pr-zerwiz--ymir-996-review — already settled for 589213c98aab
    bin/agents/eindri-review-spawn.sh --pr …/pull/996
    skipped — already reviewed (…/pr-zerwiz--ymir-996.589213c98aab… exists) — a re-done never re-reviews

The body edit was made at 15:47; both markers predate it.

## The change

Two halves, because the seal is two doors:

1. **The spine** (`bin/agents/eindri-review-spawn.sh`) asks GitHub for the pull request's `lastEditedAt` (GraphQL) and
   compares it with the head's marker. If the body or title was edited **after** the judgement and the head is the
   same, the marker is moved aside as `.rejudged-<stamp>` and the judgement is re-earned **once**. It reads
   `lastEditedAt`, never `updatedAt`: every comment moves `updatedAt` — the judge's own verdict among them, posted after
   the marker — so that signal would seat a new judge on the same head after every verdict.
2. **`judge-merge`** reopens its own marker only when a new judge was seated on that head: the spine rewrites
   `<review>.judged` before a judge starts, so a `needs-rework:` settle **older** than the judged record belongs to an
   earlier judgement. It is moved aside as `.reopened-<stamp>`, and the existing check that refuses a report older
   than the judged record makes sure only the new judge's verdict is read. A merged, void, rule or red-gate settle is
   never reopened.

Neither half narrows the guarantee they were built for: one judge per head per change, and a settled head stays
settled until something about it actually changes.

## Proof

- `bin/forge/tests/test_judge_merge.sh`: a settled rework stays settled until a judge is re-seated; after the re-seat
  the old verdict is never re-read; the new judge's approval of the same head merges; a red-gate settle is not
  reopened. With the reopen disabled, "record-only rework clears" fails. The test's fake PR now lists its files and its
  house turns T1 merges on, so the merge cases reach the seal instead of stopping at the merge tier (main measured
  57 passed, 18 failed here; now 79 passed, 0 failed).
- `.agents/tests/eindri-review-spine.test.sh`: a body edited after the judgement re-judges the same head; an edit
  before it, or none, earns nothing; a dry run moves no marker. With the comparison disabled, the first case fails.
- The GraphQL query run live, read-only: #996 answers `2026-12-04T15:45:47Z` (the body edit; its `updatedAt` is the
  judge's later comment), #997 answers nothing (never edited).

## What this does not do

It does not let a judgement be repeated at will — the spine needs a body or title edited after the marker, and
judge-merge needs a judge seated after its settle. It
does not touch the merge tier: ordinary code still needs `merge.t1` on, and rules, gates, secrets and identity still
wait for the operator.
