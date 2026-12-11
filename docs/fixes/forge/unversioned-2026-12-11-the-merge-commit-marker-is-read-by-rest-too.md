# The merge-commit marker is read by REST too, and bodies are written by REST

**Date:** 2026-12-11 · **Component:** forge · **Found by:** plan 410 CHANGE LOG, 2026-12-11 (the tower's road)

## What broke

`gh pr edit` fails on the retired *Projects (classic)* field, so a body edit silently did nothing. A gathered batch's
`MERGE WITH A MERGE COMMIT` marker lives in its body and title. `merge_flag_for_pr` read them only through
`gh pr view`, and when that read failed it chose `--squash`. `refuse_squash_of_gather` then let the squash through,
so a batch could lose every errand's history on a failed read.

## The fix

- `bin/forge/merge-method.sh`: `pr_kind_json` reads head, body and title through `gh pr view`. If that fails, it reads
  them through the REST API (`gh api repos/<owner>/<repo>/pulls/<n>`). `refuse_squash_of_gather` refuses a squash when
  neither road can read the PR: a squash is never chosen on a guess.
- `bin/forge/pr-body.sh` (new): the house's body door. `get` and `set` use only the REST API, and `set` counts only
  when the read-back matches (exit 4 otherwise).
- `bin/forge/pr-open.sh`: the read-back falls back to REST when `gh pr view` fails. A body that did not land is
  written once more through `pr-body.sh` before the mismatch is called.

## The test

`bin/gates/tests/test_merge_method.sh`: the marker read by REST when `gh pr view` fails, a squash refused on that
marker, a squash refused when neither road reads. `bin/forge/tests/test_pr_body.sh` (6): REST get and set, a
mangled read-back exits 4, a refusal exits 1, and `gh pr edit` is never called. `bin/forge/tests/test_pr_read_back.sh`
(4): the new repair mode, where `gh pr view` fails on the Projects field and the REST rewrite lands the body.

## CHANGE LOG

- 2026-12-11 — written with the fix (errand work-lands, plan 410 seal-road finding 2).
