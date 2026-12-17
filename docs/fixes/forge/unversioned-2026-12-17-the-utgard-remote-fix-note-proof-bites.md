# 2026-12-17: the utgard-remote fix note's proof now bites

**Component:** forge · **Found by:** the judge of PR 1296 (rework attempt 2)

## What was wrong

`docs/fixes/forge/2026-12-17-utgard-remote-resolves-the-home.md` proved the home-resolver fix with
`bash bin/gates/guards/defaults-guard.sh`. With no argument the ward does not judge the tree: its
argument case sets the literal word `check` and walks a path named `check`, so it prints `"none"` on
any tree, including the unfixed `origin/main`. The note also credited the whole-tree
`defaults-guard-seat-paths` gate, which is green on the unfixed base as well.

## The fix

The note's finder and proof now name the command that distinguishes base from head:

- `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` exit 1 on the `origin/main`
  file, flagging `"uses the home, never resolves it"`.
- The same command exits 0 at head, with no finding for `bin/forge/utgard-remote.sh`.

No code changed in this repair; the earlier note is the record of the resolver fix.

## Proof

- `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` on the `origin/main` file
  → exit 1, one unresolved home in `bin/forge/utgard-remote.sh`.
- At head → exit 0, none.
- `bash bin/forge/tests/test_utgard_remote.sh` → ok=10 fail=0.
