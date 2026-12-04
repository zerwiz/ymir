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

1. **The spine** compares the pull request's `updated_at` with the head's marker. If the record changed **later** than
   the judgement and the head is the same, that is new record on the same code: the marker is moved aside as
   `.rejudged-<stamp>` and the judgement is re-earned **once**. An unchanged body changes nothing, and a moved head
   needs no help.
2. **`judge-merge`** reopens its own marker on the same evidence: a settled head whose marker says
   `needs-rework: …`, with a body edited after that marker, is read again instead of answered with `already settled`.
   A **merged** settle, a **red-gate** settle and a moved head are untouched.

Neither half narrows the guarantee they were built for: one judge per head per change, and a settled head stays
settled until something about it actually changes.

## Proof

Measured on #996 itself: after the change, the spine re-seated the judge for the same head with
*the record changed since this head was judged (body edited, head unchanged) — judging it again*.

## What this does not do

It does not let a *live* judgement be repeated at will — the reopen needs a record that moved after the marker. It
does not touch the merge tier: ordinary code still needs `merge.t1` on, and rules, gates, secrets and identity still
wait for the operator.
