# The author's road sits in the body of the delivery rule

**Date:** 2026-12-06 · **Component:** gate

## What was wrong

Review found a new dated section in RULES/08, change-log entries without who or source, dated headings, and a stale
sentence in the worker profile's comment.

## The change

The road is an undated subsection of 08.4; the entries name who and source; the headings and the comment are current.
The older dated sections of RULES/08 are left to a separate errand. No behaviour changed.

## Proof

`bash bin/agents/tests/test_pr_seal_own.sh` and `bash bin/forge/tests/test_judge_merge.sh` pass.
