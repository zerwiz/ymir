## agents · 2026-12-14 — gather batch #1169 lands only what main does not already have

### Why
#1169 (four errands, gathered at 09:20Z) conflicted with main once #1161 and #1167 landed the same
`gna-arm-eindri-dispatch` skill. Three more problems came with it:
- It added a second catalogue entry, `02-144-the-judges-tripwire.md`, identical to main's `02-145`.
- It landed a `--print-arm` mode in `saga-session-start.sh`, but its own fix note (`2026-12-12-print-arm-door-superseded.md`)
  says that commit must not land.
- `test_dispatch_outside_pane.sh` went red after the merge, because main's governor (#1149) refuses to seat on a held
  machine.

### What
- Merged origin/main. The skill and its README row are main's newer text.
- Dropped the duplicate catalogue entry and the `--print-arm` change. `saga-session-start.sh` is main's version.
- The test sets `YMIR_GOVERNOR=off` like its other fixture switches.
- The comment in `eindri-start.sh` now names units and cron as its callers. A Cloudroom thread sends a Cloudroom child.
- #1168 carried a subset of this batch and was closed as a duplicate.

### Files
- `bin/agents/eindri-start.sh`, `bin/agents/tests/test_dispatch_outside_pane.sh`
- `docs/fixes/agents/2026-12-13-dispatch-from-outside-a-pane-and-the-gna-skill.md` (CHANGE LOG line)
- `docs/features/_catalogue/entries/02-144-the-judges-tripwire.md` (removed, a duplicate of 02-145)
- `docs/fixes/agents/2026-12-14-the-gather-batch-lands-only-what-main-lacks.md`

### Verified
`bash bin/agents/tests/test_dispatch_outside_pane.sh`: every case ok (it was red on the merged tree before the switch).
`bash -n bin/agents/eindri-start.sh` passes.

## CHANGE LOG

- **2026-12-14** — opened (the heart's PR loop).
