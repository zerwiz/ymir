# A stacked PR is moved before its base is deleted

**Date:** 2026-12-11 · **Component:** forge · **Found by:** plan 410 CHANGE LOG, 2026-12-11 (the tower's road)

## What broke

Every merge door ran `gh pr merge … --delete-branch`. When another open pull request was stacked on that head
branch, GitHub closed it the moment the branch was deleted. The stacked work then looked finished while it waited
on no review at all.

## The fix

`bin/forge/merge-method.sh` gains `retarget_stacked` and `delete_branch_flag`. Before a merge, the door reads the
PR's head and base by REST and lists every open PR whose base is that head. It moves each one onto the merged PR's
own base (`gh api -X PATCH repos/<owner>/<repo>/pulls/<n> -f base=<base>`) and says so on stderr. Only then does it
ask for `--delete-branch`. When the stack cannot be read, or one PR cannot be moved, the branch is kept: the merge
still happens, and nothing is closed. All four merge doors use it: `pr-seal.sh seal`, the judged, author and
operator roads of `pr-seal.sh` (through the real gh past the smith shim, `MERGE_GH`), `ship.sh` and
`queue-warden.sh`.

## The test

`bin/gates/tests/test_merge_method.sh`: two stacked PRs are retargeted to the base and the flag is given; with nothing
stacked the flag is given; a PR that cannot be moved, an unread stack and an unread head all keep the branch; the
retarget is said. `test_pr_seal_own.sh` (32) and `test_pr_seal_operator.sh` (16) still pass.

## CHANGE LOG

- 2026-12-11 — written with the fix (errand work-lands, plan 410 seal-road finding 1).
