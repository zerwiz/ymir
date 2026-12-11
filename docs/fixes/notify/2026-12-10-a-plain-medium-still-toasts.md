# A plain MEDIUM still toasts, and the hour has a default

**Date:** 2026-12-10 · **Component:** notify (`bin/notify/send.sh`, its test and its records)

The rework of PR 1030. It answers the judge's two items, and corrects one sentence in the note it follows,
[`2026-12-10-every-click-opens.md`](2026-12-10-every-click-opens.md), which said a plain MEDIUM line no longer
reaches the desktop (RULES/06 §3: a correction is a new note citing the old).

## What was wrong

1. **The MEDIUM desktop leg was removed without a word.** The previous change made the desktop leg run only for a
   line that needs the operator (HIGH and up), answers a question (`--ask`) or finished something (`--done`). That
   took the desktop road from every plain MEDIUM caller, three of them measured: `bin/voice/rodd-helm.sh:111`
   (Rödd's refusals, which pass `--no-telegram` and so had nothing left but the record), `bin/time/week-pass-lib.sh:109`
   and `bin/time/nornir-job-private-scan.sh:250`. No brief, plan or operator's word asked for that; plan 230 is
   about what a toast OPENS, not about which lines toast.
2. **`YMIR_NOTIFY_HOUR` had no documented default.** The door read it, the test set it, and the header never named
   it, so the quiet-hour judge was a hidden tunable (RULES/07).

## What changed

- The desktop leg runs for every line above INFO again, quiet hours unchanged (a MEDIUM waits out 23:00–06:00).
  What the previous change added stays: the title says `Needs you:` (HIGH and up), `Needs your answer:` (`--ask`)
  and `Done:` (`--done`); a plain MEDIUM keeps its own words, and the title still ends with what the click opens.
- `bin/notify/send.sh`'s header carries an environment list with one documented default each, `YMIR_NOTIFY_HOUR`
  among them (`00`–`23`, default the current hour, `date +%H`). `--help` now prints the header through its exit
  line by pattern, so the list cannot slide out of the printed help again.
- Two gates the pull request carried red are mended, because a red gate blocks the merge: the leak test
  `bin/notify/tests/test_toast_never_leaks.py` is executable (RULES/12 · RULES/23), and
  `.agents/config/gimle.env.example` has its row in `.agents/home-contract.yaml` (RULES/42).

## Proof

- `python3 bin/notify/tests/test_alert_owner_road.py` — 24 proofs, including the restored ones: a plain MEDIUM
  toasts with its own words, a MEDIUM at 03:00 does not, and the three title prefixes still say what they say.
- `python3 bin/notify/tests/test_send_buttons.py` · `bash bin/notify/tests/test_send_names_the_machine.sh` ·
  `bash bin/notify/tests/test_open_target.sh` · `python3 bin/notify/tests/test_toast_never_leaks.py` ·
  `python3 bin/records/tests/test_comms.py` — the rest of the door's proofs, all green.
- `bin/gates/guards.sh --base origin/main` — every tree ward that judges this diff passes; the one finding left
  (the areas canon) is inherited from main, in files this change did not touch.
- `bin/gates/checks.d/0520-notify-buttons-on-the-line.sh` and `0511-alarm-names-the-machine.sh` — both green.
- `bash bin/gates/checks/home-contract-check.sh` — clean, 76 rows.

## What is not closed

- The regenerated `bin/` registers are stale on main in folders this change never touches (`bin/agents`,
  `bin/forge`, `bin/collab`, `bin/records`, `bin/seat`, `bin/voice`, and the capabilities table), so
  `registers-guard` is red there whichever branch asks. This change updates only the registers its own files
  move (`bin/notify/INDEX.md`, `bin/gates/INDEX.md`); the rest is a whole-tree sweep for the helm, not a side
  effect of a notify fix.
- `bin/gates/fixes.sh` still does not list `notify` as a component, so `fixes.sh list notify` refuses even though
  the directory is full of notes. `validate` reads the directories and judges them all, so nothing is lost; the
  list is a convenience gap, older than this change.

## CHANGE LOG

- **2026-12-10** — written for the rework of PR 1030 (judge items 1 and 2), citing
  `2026-12-10-every-click-opens.md`, whose sentence "a plain MEDIUM line … no longer the desktop" is corrected by
  this note.
