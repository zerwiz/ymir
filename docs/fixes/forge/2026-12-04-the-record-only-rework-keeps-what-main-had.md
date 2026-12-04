# The record-only rework keeps what main had, and keys on the right signals

**Date:** 2026-12-04 · **Component:** forge (judge-merge) and agents (the review spine)

## What was wrong

The first commit of the record-only rework (#997) was written over older copies of its two files, so beside its own
change it deleted what main already had: `judge-merge.sh` lost its card, the void check (`verdict_void`, plan 387) and
the operator's merge rule (`merge_rule_allows`, plan 394); `eindri-review-spawn.sh` lost the second death signal for a
stale judge claim (`stale_holder_dead`, #994). Its two signals were also wrong:

- the spine compared the pull request's `updatedAt` with the head's marker, but every comment moves `updatedAt`,
  the judge's own verdict among them, so each verdict would have seated another judge on the same head;
- judge-merge compared `updatedAt` with its settle and then re-read the **same** old report, so a sweep between the
  body edit and the new judge's verdict re-settled the old rework, and the new verdict was then answered with
  `already settled`.

## The change

Both files start again from main, with only the rework's two halves added: the spine reads `lastEditedAt` (body and
title edits only), and judge-merge reopens a `needs-rework:` settle only when the judged record is newer than it (a
judge was re-seated on that head). The details and proof are in
`2026-12-04-a-record-only-rework-could-never-clear.md`.

## Proof

`bin/forge/tests/test_judge_merge.sh` 79 passed, 0 failed; `.agents/tests/eindri-review-spine.test.sh` all pass. Each
new case fails when its half is disabled.
