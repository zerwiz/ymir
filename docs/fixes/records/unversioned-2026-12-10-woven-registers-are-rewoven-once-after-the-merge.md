## records · unversioned · 2026-12-10 — woven registers are rewoven once, from the merged tree, after the merge

Merging main into an open branch took 10–15 minutes on the heart: `regenerate-on-merge.sh` ran the whole
`inventory.sh` (about two minutes) for every conflicted `INDEX.md`. It was also wrong. Git's `ort` merge calls a driver
before it writes the merged files, so the generator wove the pre-merge tree. PR #1029, merged up twice that day, came
out with a stale capability register both times.

There was a second fault. `weave-features.sh --install`, run by every CI-gate pass, seated the driver with an
**absolute** path. `.git/config` is shared by every worktree, so the driver pointed into whichever worktree ran the gates
last, and failed once that worktree was reaped.

### What changed

- `bin/records/regenerate-on-merge.sh` keeps our side of a conflicted woven document at once, and writes its path to
  `<git-dir>/WEAVE_OWED`.
- `bin/records/reweave-owed.sh` (new) runs each generator the owed paths need once, from the merged tree. It stages the
  woven files it changed and clears the debt; `--check` says whether a reweave is owed.
- `.githooks/post-merge` (new) calls it after every merge. After a merge that stopped on a real conflict, run it by
  hand once the merge is committed.
- `bin/records/weave-features.sh --install` seats the relative driver command, as `seat-woven-driver.sh` already did.

### Proof

`bin/gates/tests/test_reweave_once_after_merge.sh` (gate `9290-reweave-once`) builds two branches that both change two
woven registers and an ordinary file. The merge completes, the generator runs exactly once, the register lists both
sides' files, it is staged, and the debt is cleared. A conflict in an ordinary file still stops the merge. On main's
driver the test fails: the register is woven from the pre-merge tree and nothing is staged.
`test_regenerate_on_merge_cleanup.sh` still passes.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Implement this".
