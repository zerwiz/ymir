# Checks that lie — correction (2026-12-17)

**Component:** gates · **Found by:** review of PR 1296

The 2026-12-11 note that stood here was wrong on three counts and duplicated records already on main:

- it claimed `ymir_errand close` took an `evidence` argument; the door on main (PR #1052) takes `--pr` instead;
- it claimed `tests/test_relaunch_one_seat.sh` failed 2/3 on the base; the base passes 6 ok, 0 failed;
- the NDA-guard and reap faults it described are already recorded on main in
  `unversioned-2026-12-14-the-nda-guard-never-passes-what-it-did-not-read.md` and
  `unversioned-2026-12-14-the-reap-test-rests-on-the-door.md`.

What this branch actually changes is recorded in:

- `docs/fixes/mcp/unversioned-2026-12-17-the-mcp-close-test-follows-the-pr-close.md`
- `docs/fixes/gate/unversioned-2026-12-17-the-two-leftover-tests-are-gated.md`
- `docs/fixes/forge/2026-12-17-utgard-remote-resolves-the-home.md`
- `docs/fixes/forge/unversioned-2026-12-17-the-utgard-remote-fix-note-proof-bites.md`

## CHANGE LOG

- 2026-12-11 — written with the gather branch.
- 2026-12-17 — corrected: the note's claims were false; it now points to the accurate notes.
- 2026-12-17 — added the forge note to the list of what the branch changes.
