# The author's-road documents take the living form

**Date:** 2026-12-06 · **Component:** gate

## What was wrong

Review found two change logs in RULES/08, an appended section in the send-an-eindri runbook, a doubled paragraph and a
dated patch label in two fix notes.

## The change

One change log, last, in RULES/08; the runbook states both roads in its body with one change-log entry; the doubled
paragraph and the label are gone. Documentation only.

## Proof

`grep -c '^## CHANGE LOG' RULES/08-delivery-gate.md` prints 1.
