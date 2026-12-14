## agents · unversioned · 2026-12-14 — the outside-pane dispatch test guards main's road

### Why
The judge's three items on #1169 (`3a6a43c8e`): the branch's `eindri-start.sh` block forged `HERDR_ENV=1` and forced
`--tab`, so outside a pane `home_workspace` asked `herdr pane current` and put the worker's tab in the operator's
focused workspace instead of the `arm` workspace, and `YMIR_HERDR_OUTSIDE=0` was bypassed. Main's #1150
(`can_seat_eindri`) already seats this dispatch correctly. The test's fake herdr did not answer `status --json`, so it
failed on main for the wrong reason, and two fix notes claimed things that are false on main.

### Files
- `bin/agents/eindri-start.sh` (back to main's)
- `bin/agents/tests/test_dispatch_outside_pane.sh`
- `docs/fixes/agents/2026-12-13-dispatch-from-outside-a-pane-and-the-gna-skill.md`,
  `docs/fixes/agents/2026-12-14-the-gather-batch-lands-only-what-main-lacks.md`

### What
The block is dropped. The fake herdr answers `{"server":{"running":true}}` and lists an `arm`-labelled workspace,
records every argument, and the test asserts `tab create --workspace <arm id>`, that `pane current` is never called,
that `YMIR_HERDR_OUTSIDE=0` is refused by name, and keeps the server-down refusal. The header no longer names a
Cloudroom thread as a caller. Both notes say what lands, with CHANGE LOG lines.

### Verified
`bash bin/agents/tests/test_dispatch_outside_pane.sh`: 6 ok. With the dropped block put back: 3 FAIL (tab in `w9`,
`pane current` asked, `YMIR_HERDR_OUTSIDE=0` not refused).
