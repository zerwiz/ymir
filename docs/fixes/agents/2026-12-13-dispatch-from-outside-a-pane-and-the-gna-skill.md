# agents · 2026-12-13 — a dispatch from outside a herdr pane is guarded by a test

## Files

- `bin/agents/tests/test_dispatch_outside_pane.sh` — new, fenced: drives `eindri-start.sh` from a shell with no
  `HERDR_ENV` against a fake herdr whose server answers `status --json` and lists an `arm` workspace

## Why

On 2026-12-13 `eindri-start.sh` from a shell outside a herdr pane (a unit, a cron) failed with `error: no herdr
session — cannot seat an Eindri`, although the herdr server ran. Main's #1150 mended that in `bin/seat/herdr-run.sh`
(`can_seat_eindri`): the `eindri` verb seats such a dispatch when the server answers, in a tab of the workspace the
home names (`YMIR_HERDR_WORKSPACE`, default `arm`), and `YMIR_HERDR_OUTSIDE=0` keeps the in-pane-only rule. Nothing
proved that road end to end through `eindri-start.sh`.

## Fix

No launcher change lands. The test guards #1150's road: outside a pane, with the server answering, the worker is
seated; it sits in a tab of the `arm` workspace (`tab create --workspace w5`); no pane is split and `herdr pane
current`, which names the operator's focused pane, is never asked; `YMIR_HERDR_OUTSIDE=0` is refused by name; with no
server answering the dispatch is refused by name.

## Proof

- `bash bin/agents/tests/test_dispatch_outside_pane.sh` — 6 ok on main's `eindri-start.sh` and `herdr-run.sh`.
- With the block this branch first carried in `eindri-start.sh` (a forced `HERDR_ENV=1` and `--tab`), three cases
  fail: the tab goes to the focused workspace `w9`, `pane current` is asked, and `YMIR_HERDR_OUTSIDE=0` is not refused.

## Not changed

- `bin/agents/eindri-start.sh` and `bin/seat/herdr-run.sh` are main's.
- The engine road (`--id`, `src/ymir_runtime/`) already gates on the server, not on `HERDR_ENV`.

## CHANGE LOG

- **2026-12-14** — the heart's PR loop, landing this through #1169: the skill and its README row reached main first, through #1161 and #1167. Main's newer text is kept, which says a Cloudroom thread sends Cloudroom children. This branch now lands only the `eindri-start.sh` change for units and cron, and its test. The test sets `YMIR_GOVERNOR=off`, because main's governor (#1149) would otherwise refuse a held test machine.
- **2026-12-14** — the heart's PR loop, for the judge's three items on #1169 (`3a6a43c8e`): the `eindri-start.sh`
  block is dropped (it forged `HERDR_ENV=1`, put the tab in the focused workspace and bypassed
  `YMIR_HERDR_OUTSIDE=0`; #1150 already seats this dispatch). The note now says only the test lands. Removed: the
  claims that herdr-run is unchanged, that nothing else sets `HERDR_ENV` and that the case fails without the fix, and
  the Files rows for the skill and the skills README, which this diff does not carry.
