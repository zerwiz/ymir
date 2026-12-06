# CI proves the author's door

**Date:** 2026-12-06 · **Component:** gate

## What was wrong

`bin/agents/tests/test_pr_seal_own.sh` was named by no file in `bin/gates/checks.d`, so CI never ran it.

## The change

`bin/gates/checks.d/9230-pr-seal-own.sh` runs it. RULES/08, the delivery topic and the core also state that the road
covers only the errand that owns the branch: rework and ship errands are refused.

## Proof

`bash bin/agents/tests/test_pr_seal_own.sh` — 23 passed.

RULES/08 was brought to the living-document form after main changed RULES/06: the superseded lines now name the
exception in place, with the old wording in its CHANGE LOG.

RULES/08 was brought to the living-document form after main changed RULES/06: the superseded lines now name the
exception in place, with the old wording in its CHANGE LOG.
