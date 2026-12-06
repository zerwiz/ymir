# RULES/08 folds its dated sections into the body

**Date:** 2026-12-06 · **Component:** agents

## What was wrong

RULES/08 still carried nine sections in the older form (`## 2026-11-05 (appended)`, `## Appended 2026-11-06`, …),
each patching the text above it. RULES/06 §1 now says a document's body is the latest text and that such sections are
folded in when the document is next touched; ymir PR #1007 touched RULES/08, so the review asked for the fold. The
author's road was also named three times, as parentheticals inside appended sections.

The worker profile's `$comment` said the profile refuses `git merge`. It does not: `git merge` is allowed (the same
comment's 2026-11-21 correction says so).

## The change

- RULES/08 is one living document: 08.1 holds the PR law, the documents-only road, the batch road and *Merged is not
  done*; 08.4 holds *Who reviews*, *When a pull request merges*, *Who merges*, *Who mends a pull request* and the
  author's road, named once. No rule in force was dropped; text that was no longer true (human review in Glitnir as
  step 5, "Exception: None", the append-only footer) left the body. The CHANGE LOG names where each old section went.
- `.agents/harnesses/claude-worker.settings.json`: "and `git merge`" removed from that sentence.

## Proof

`grep -nE '^## (20|Appended)' RULES/08-delivery-gate.md` → nothing. `python3 -m json.tool
.agents/harnesses/claude-worker.settings.json` → valid. `bash bin/agents/tests/test_pr_seal_own.sh` and
`bash bin/forge/tests/test_judge_merge.sh` still pass.
