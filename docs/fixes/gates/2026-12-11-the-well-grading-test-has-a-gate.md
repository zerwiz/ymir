# The well's grading test has a gate

**Date:** 2026-12-11 · **Component:** gates (pull request 1043)

## What was wrong

`bin/records/test_mimir_grade_documents.py` proves `mimir.sh grade --no-documents`, but no gate ran it, so CI would
never notice it go red. The same gap was a judge's item on pull request 1048.

## The fix

`bin/gates/checks.d/0557-well-grades-documents-once.sh` runs it on every push and in CI.

## Proof

```
python3 bin/records/test_mimir_grade_documents.py     # OK
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1043. Source: fixing the class of pull request
  1048's judge item ("a new test runs in no CI gate").
