# The gather's help shows exit 4, and the pre-push empty refusal is proved

**Date:** 2026-12-04 · **Component:** forge (`bin/forge/gather.sh`)

## What was wrong

The judge's re-review of #996 found two gaps in the empty-batch refusal:

1. The header's `Exit:` line grew to line 39 when code 4 was added, but `--help` still printed
   `sed -n '2,38p'`, so `gather.sh --help` stopped at "3 a merge conflict (named)" and never showed
   the new code.
2. `bin/gates/tests/test_gather_refuses_empty.sh` ran only with `--no-pr`, so the base never moved and
   the second `refuse_empty` (before the push) was never exercised: removing it left the test green.

## The change

- `--help` prints through line 39, the header's last line.
- The test gains a third case: a gate that pushes the batch's own change to main while it runs. The
  catch-up merges the moved base in, the batch is empty again, and the gather exits 4 before the push
  with no batch branch on the remote.

## Proof

`bin/gates/tests/test_gather_refuses_empty.sh`: 9 passed, 0 failed. With only the pre-push
`refuse_empty` call removed: 8 passed, 1 failed.
