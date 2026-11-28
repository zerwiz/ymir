# seat · unversioned · 2026-11-28 — the arm comes back after a boot, and is watched from outside

## What happened

The heart restarted and no arm came back. Nobody answered on its channel until an arm was seated by hand
that evening (plan 392 §1). The two stopgaps written that night — a boot script with its unit on the
heart, and a watcher on one other machine — lived outside the repository: untested, never updated, and
tied to one fleet's names.

## What changed

- `bin/seat/arm-seat.sh` — seats pi in the herdr workspace `arm`, gives it the session lock, connects the
  channel, then watches it. Unit `ymir-arm`.
- `bin/seat/arm-watch.sh` — the outside watcher. Unit and timer `ymir-arm-watch`.
- `bin/fleet/role.sh` — two reads: `heart` and `is-heart`. No fleet, or a fleet of one, is its own heart.
- `config/units.yaml` · `bin/engine/units.py` — a `gate:` (`heart` · `not-heart`) seats each unit on one
  side only, and turns it off on a machine that changed sides.
- `bin/engine/ymir-install.sh` — `step_arm`.
- `bin/seat/herdr-unit-lib.sh` — the herdr server unit has one text, shared with `review-seat.sh`.

## What the repository's version does differently from the stopgaps

- It supervises. The stopgap ran once and stayed "active" after the arm died; now the loss of the pi
  process, or of a free channel, ends the unit non-zero and systemd seats the arm again.
- pi is seated in the tree the script runs from (the pinned runtime), not in a working clone
  (`YMIR_ARM_HOUSE` overrides).
- A live channel holder is foreign when it is not the pi in the arm's pane, whatever its directory.
- A live session lock held by someone else, after the lock-holder unit is stopped, starts no second pi.
- pi is found through `herdr pane process-info`, not through `/proc`.
- A machine with no channel configured seats the arm without one, and its watcher judges the lock only.
- The heart is read from the fleet registry. The watcher reads the heart's doors from its pinned runtime.
- The watcher sends from this machine's own bot, as before; with none, through `bin/notify/send.sh`.
- Both unit names are the stopgaps' arm name or a `ymir-arm-` name, so an update rewrites a hand-written
  `ymir-arm` or `ymir-arm-watch` unit and logs the old lines in `units-replaced.log`.
- The arm unit is off the update's restart list, so an update never raises it and never rolls back for it.

## Proof

`bin/seat/tests/test_arm_autoboot.sh`: stand-ins for herdr, systemctl, loginctl, ssh and pi on a scratch
HOME. **Not proved: a real reboot.** That is the first thing to do after merge.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
