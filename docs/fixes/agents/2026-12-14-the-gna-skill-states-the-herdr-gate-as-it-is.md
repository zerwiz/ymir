# The gna skill states the herdr gate as it is on main

**Component:** agents · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder), from the judge's item 2 on #1161

## What was wrong

`.agents/skills/gna-arm-eindri-dispatch/SKILL.md` (section 4) and the fix note
`docs/fixes/agents/2026-12-13-the-gna-skill-for-the-arm-eindri-and-cloudroom.md` said, in the present tense, that
`eindri-start.sh` refuses outside a herdr pane and that the refusal is correct. Since #1150, `bin/seat/herdr-run.sh`
`can_seat_eindri()` seats from outside a pane whenever a herdr server answers (`YMIR_HERDR_OUTSIDE`, default 1). It
refuses only when no server answers, herdr is absent, or `YMIR_HERDR_OUTSIDE=0` / `YMIR_HERDR_PANES=0` is set, and the
refusal names that reason (`herdr-run.sh` lines 396-401).

## What changed

Both documents now state the gate as it is on main. Each records the change in its CHANGE LOG. No code changed.

## Proof

`sed -n '94,103p;395,402p' bin/seat/herdr-run.sh` shows `can_seat_eindri` and the reasons it names.

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder).
