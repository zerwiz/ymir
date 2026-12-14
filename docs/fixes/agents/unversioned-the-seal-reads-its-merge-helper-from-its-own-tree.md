## agents · unversioned · 2026-12-14 — the seal reads its merge helper from its own tree

### Why
`bin/agents/pr-seal.sh` sourced `bin/forge/merge-method.sh` through `$ROOT`, and `$ROOT` honours `BROKK_ROOT_OVERRIDE`. A seat whose environment carried a stale override (an old checkout, 264 commits behind) sourced an old helper. That helper has no `delete_branch_flag`, and no `MERGE_GH` or repo argument. Seen on #1129, #1132, #1147 and bilskirnir#48, and reported again by the judge that merged #1179.

The fault had four sites, and each failed in its own way:

- The seat's road (`seal <n>`): `delete_branch_flag` was "command not found", so the `&&` chain skipped `gh pr merge` and the seal failed outright.
- The judged and author roads, `merge_flag_for_pr`: the old helper ignored `MERGE_GH` and the repo, so it read the method of the cwd's repo, not of `--repo`. That is wrong for a cross-repo seal.
- The judged and author roads, `refuse_squash_of_gather`: the same, so the gathered-batch ward read the wrong repo.
- The judged and author roads, `delete_branch_flag`: "command not found" after every merge, and the branch was silently kept.

### Fix
One variable, `MERGE_METHOD="$SCRIPT_DIR/../forge/merge-method.sh"`, is set beside `$ROOT`. All four sites source it, so one merge reads one helper, the one that ships beside the door. `$ROOT` still serves what it served before (`check-rollup.py`, `well-write.sh`, the seat's clone).

`bin/forge/ship.sh` and `bin/forge/queue-warden.sh` also source the helper through `$ROOT`, but their `$ROOT` is resolved from their own directory and takes no override, so they are not part of this fault.

### Test
`bin/agents/tests/test_pr_seal_stale_root.sh` points `BROKK_ROOT_OVERRIDE` at a scratch tree whose `merge-method.sh` lacks `delete_branch_flag` and would pick `--rebase`. On each road (judge, author, seat) it asserts one merge, `--squash` from the real helper, `--delete-branch`, and no "command not found". On the old head it fails 6 of 12, and on this head it passes 12 of 12.

### Files
- `bin/agents/pr-seal.sh`
- `bin/agents/tests/test_pr_seal_stale_root.sh`

## CHANGE LOG

- 2026-12-14 — filed with the errand `seal-helper-from-its-own-tree` (one site, `delete_branch_flag` on the judged road).
- 2026-12-14 — rework of PR #1201 (errand `rework-1201-de194f1`), for the judge's three items: the whole class (all four sites) now reads `$MERGE_METHOD`. The test was added. The note moved from `docs/fixes/seat/` to `docs/fixes/agents/`, under a whole slug.
