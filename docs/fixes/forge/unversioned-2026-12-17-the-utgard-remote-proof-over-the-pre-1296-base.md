# 2026-12-17: the utgard-remote proof, re-measured over the pre-#1296 base

**Component:** forge · **Found by:** the judge of PR 1297 (rework attempt 2)

## What was wrong

The correction note `docs/fixes/forge/unversioned-2026-12-17-the-utgard-remote-fix-note-proof-bites.md`
repeated two false claims: that `defaults-guard.sh check bin/forge/utgard-remote.sh` exits 1 on the
`origin/main` file, and that the whole-tree `defaults-guard-seat-paths` gate was green on the unfixed
base. `origin/main` is `9c98402e7` (the merge of PR #1296) and already carries `ymir_home_root` at
`bin/forge/utgard-remote.sh:47`, so that check exits 0 there. On the pre-#1296 tree (`9c98402e7^1`,
`889e11044`) the whole-tree ward exits 1 with `"uses the home, never resolves it"` for
`bin/forge/utgard-remote.sh`, so the gate was red there. The ward's empty-argument branch does
`set -- check`, so a bare invocation does judge the whole tree.

The branch had also rewritten in place the main-branch note
`docs/fixes/forge/2026-12-17-utgard-remote-resolves-the-home.md` (RULES/06 §3: `docs/fixes/` is a data
log, corrected by a new note, never rewritten), and edited in place
`docs/fixes/gates/unversioned-2026-12-11-checks-that-lie-the-ward-that-passes-by-testing-the-wrong-thing.md`.

## The fix

- Restored both existing notes verbatim to their `origin/main` text.
- Corrected `docs/fixes/forge/unversioned-2026-12-17-the-utgard-remote-fix-note-proof-bites.md` to measure
  the proof over the reproducible pre-#1296 base:
  `git show 9c98402e7^1:bin/forge/utgard-remote.sh` → `defaults-guard.sh check` exits 1 with
  `"uses the home, never resolves it"`; at head `defaults-guard.sh check bin/forge/utgard-remote.sh`
  exits 0.
- No code changed in this rework.

## Proof

- Pre-#1296 file → `bash bin/gates/guards/defaults-guard.sh check "$tmp"` exit 1, one unresolved home.
- At head → `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` exit 0, none.
- Whole-tree ward: exit 1 on `9c98402e7^1` with the finding for `bin/forge/utgard-remote.sh`; exit 0 at head.
- `bash bin/forge/tests/test_utgard_remote.sh` → ok=10 fail=0.
- `bash .agents/tests/defaults-guard-seat-paths.test.sh` → exit 0.

## CHANGE LOG

- 2026-12-17 — written with the rework (attempt 2 on PR 1297).
