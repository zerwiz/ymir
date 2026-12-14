# Forge: a worker file planted in the judge's tree voids the verdict

**Plan 387, requirement 3. Build queue row 1.11.**

## Why

The void check read two things: the judge's report, and the pull request's file list. A worker file written straight
into the tree the judge sat in was in neither, so the approval merged.

## What changed

| File | Change |
|---|---|
| `ymir/tripwire.py`, `ymir/cli.py` | New verb `ymir tripwire <tree> [--task <id>]`. It names every untracked, ignored, edited or committed file in the tree that is a worker's: `REPORT.md`, `PLAN.md`, `NOTES.md`, `brief.md`, `.eindri/`, or the judged errand's `<id>.status`. |
| `bin/forge/judge-merge.sh` | Before an APPROVE is carried out, the tree in the judge's seat record is searched. Tripped: the verdict is void, the pull request is told which file, and the arm holder is woken. A tree that cannot be searched holds the approval, unsettled. |

A file the default branch gave the tree is not a plant. The repository tracks its own `REPORT.md`, so a name alone
would void every verdict.

## Limits

- A judge tree that is already removed cannot be searched. The door says so and carries the approval on.
- The door and the verb run from the tree the door is called from. Plan 387 requirement 4 (run the guard from the root
  checkout) is still owed: build queue row 2.5.
- Only an APPROVE is checked. A rework already blocks the merge.
- A void stays settled for its head. After the file is removed, a new head is judged.

## Tests

- `bin/forge/tests/test_judge_merge.sh`, cases 6g: a planted or rewritten worker file merges nothing. These failed on
  `main`, where each one merged.
- `tests/core/test_tripwire.py`: the verb alone, including a tree it cannot search.
