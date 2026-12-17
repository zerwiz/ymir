# 2026-12-17: the utgard-remote fix note's proof now bites

**Component:** forge · **Found by:** the judge of PR 1296 (rework attempt 2)

## What was wrong

`docs/fixes/forge/2026-12-17-utgard-remote-resolves-the-home.md` proves the home-resolver fix with
`bash bin/gates/guards/defaults-guard.sh` and credits the whole-tree `defaults-guard-seat-paths` gate.
The first repair of that proof repeated two false claims: that the check exits 1 on the `origin/main`
file, and that the whole-tree gate was green on the unfixed base.

- `origin/main` is `9c98402e7` (the merge of PR #1296) and already carries `ymir_home_root` at
  `bin/forge/utgard-remote.sh:47`, so that check exits 0 there.
- On the pre-#1296 tree (`9c98402e7^1`, `889e11044`) the whole-tree ward exits 1 with
  `"uses the home, never resolves it"` for `bin/forge/utgard-remote.sh`; the
  `defaults-guard-seat-paths` gate was red there, not green.
- A bare `defaults-guard.sh` is not a whole-tree ward: its empty-argument branch does `set -- check`
  without re-entering the `check) shift ;;` branch, so `TARGETS` becomes the literal string `check`;
  the grep and find then read a path that does not exist and the ward exits 0 vacuously. Explicit
  `defaults-guard.sh check` (with no paths) is what judges the default directories.

## The fix

No code changed in this repair. `docs/fixes/forge/2026-12-17-utgard-remote-resolves-the-home.md` is
restored verbatim to its `origin/main` text, and this new note carries the correction (RULES/06 §3:
`docs/fixes/` is a data log, corrected by a new note citing the old, never rewritten in place). The
same restore was applied to the other existing fix note this branch had edited in place,
`docs/fixes/gates/unversioned-2026-12-11-checks-that-lie-the-ward-that-passes-by-testing-the-wrong-thing.md`.
Neither existing note was edited to add the biting command or the forge-note list; both carry
exactly their `origin/main` text, and this note is where those additions live.

The reproducible pre-#1296 base is `git show 9c98402e7^1:bin/forge/utgard-remote.sh`:

```bash
tmp="$(mktemp --suffix=.sh)"
git show 9c98402e7^1:bin/forge/utgard-remote.sh >"$tmp"
bash bin/gates/guards/defaults-guard.sh check "$tmp"
rm -f "$tmp"
# exit 1: "uses the home, never resolves it" for that file
```

## Proof

- Pre-#1296 file (`git show 9c98402e7^1:bin/forge/utgard-remote.sh`):
  `bash bin/gates/guards/defaults-guard.sh check "$tmp"` → exit 1, one unresolved home in
  `bin/forge/utgard-remote.sh`.
- At head: `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` → exit 0, none.
- Whole-tree ward, explicit `bash bin/gates/guards/defaults-guard.sh check` (no paths): exit 1 on
  the pre-#1296 tree (`9c98402e7^1`) with the finding for `bin/forge/utgard-remote.sh`; exit 0 at
  head. Bare `defaults-guard.sh` exits 0 on the unfixed tree as well, so it proves nothing.
- `bash bin/forge/tests/test_utgard_remote.sh` → ok=10 fail=0.
