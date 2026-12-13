# A closed, unmerged pull request lands nothing, so it cannot settle a report

**Date:** 2026-12-13 · **Component:** agents (`bin/agents/veil.py`, `bin/agents/veil.sh`,
`bin/agents/tests/test_veil_reaches_the_arm.sh`)

## What was wrong

`settled_by()` in the Veil's sweep treated a **CLOSED** pull request like a **MERGED** one. A report whose
text (or whose review errand's name) named a closed, unmerged PR was written off as `SETTLED`: it left the
pending list, the arm holder was never asked for a receipt, and it never reached `cmd_answer`, where
`owed_row()` writes the landing duty. `bin/forge/landing_owed.py` counts only an OPEN or MERGED PR as
landed, so the work behind that report went silently unowed.

It was measured, not reasoned about: a ship report naming the real closed PR #1087 swept to `settled=1`
with an empty pending list, while the branch it described was carried by no open or merged pull request.

## What changed

- **A CLOSED PR settles only when nothing is left to land.** The sweep now asks
  `owed_row(it, check=True)` before writing the `settled` event. When a landing duty comes back — a ship
  errand whose branch no OPEN or MERGED PR carries, commits on no remote, a refused push — the item stays
  `UNRECEIVED`, keeps being resent to the arm, and waits for the receipt that writes the duty.
- **A scout or review errand on a CLOSED PR still settles**, as does a report whose branch another OPEN or
  MERGED PR carries: `owed_row` finds nothing to land, which is exactly the question the sweep asks.
- **The settle cache keeps the answer, not only the when, and the landing decision with it.**
  `settle-asked.json` holds `{"ts": …, "st": …, "owed": {"agent <errand>": owes}}` per PR URL. Inside
  `VEIL_SETTLE_EVERY_S` (600) neither the PR's state nor a report's landing duty is asked again, so a closed,
  unlanded report that stays `UNRECEIVED` by design costs GitHub nothing on the sweeps that follow. Measured
  with a logging `gh`: five such reports cost 11 calls on the first sweep and 0, 0 on the next two. A cache
  written by the older code (a bare number, or a state without the duty) still throttles and is upgraded on
  the next ask.
- **The header and the note say the rule.** `bin/agents/veil.sh`'s SETTLED paragraph and
  `docs/fixes/agents/2026-12-13-the-arm-is-shown-every-veil-id.md` now name the closed-PR condition instead
  of saying "MERGED or CLOSED" flatly.

## Proof

- `bash bin/agents/tests/test_veil_reaches_the_arm.sh`: 27 passed, 0 failed. The third section adds: a
  ship report on the CLOSED PR with an unlanded branch stays `UNRECEIVED` and in `pending`; a review (scout)
  errand on the same CLOSED PR still settles; no `settled` event is written for the unlanded one; and a second
  sweep inside `VEIL_SETTLE_EVERY_S` adds no `pr view` and no `pr list` line to the fake `gh`'s log. On the
  judged head `532861350591` the closed-PR checks fail (21 passed, 3 failed); on `4a90010c3` the throttle
  check fails (26 passed, 1 failed). On `origin/main` the set fails because main has no SETTLED stage at all.
- `bash bin/agents/tests/test_veil.sh`: 26 passed, 0 failed — the arm contract is unchanged by this item.
- `bash bin/ward/tests/test_trouble.sh` and `bash bin/gates/tests/test_queue_warden.sh`: all pass, untouched
  by this commit.
