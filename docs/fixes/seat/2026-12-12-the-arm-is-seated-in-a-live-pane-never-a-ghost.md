## seat · 2026-12-12 — the arm is seated in a live pane, never in a ghost

### Why

`ymir-arm.service` on the heart failed four times in a row and systemd gave up (`Start request repeated too quickly`). Each
run said `{"error":{"code":"pane_not_found","message":"pane w3T:p1 not found"}}`, then `ymir-arm: pi did not start in
w3T:p1`.

Read on the heart: the `arm` workspace `w3T` lists three panes. `w3T:p1` and `w3T:p2` were restored from herdr's snapshot
after a restart: an old pi session is named, but no terminal stands behind them, and `herdr pane process-info --pane
w3T:p1` answers `pane_not_found`. Only `w3T:p3`, a plain shell, is live. `arm_pane()` took the FIRST listed pane, so every
restart tried to run pi in the ghost. Plan 405 already called `w3T:p1` a ghost.

### What changed

- `bin/seat/arm-seat.sh`: `arm_pane()` returns the first pane of the arm's workspace that answers `process-info` with pi
  in its foreground. A ghost, or a shell someone else stands in, is never chosen.
- When no live pane holds pi, `ensure` opens a FRESH tab in the arm's workspace (`herdr tab create --workspace`), or
  creates the workspace when it is missing. A tab it opened and could not seat is closed, so failing restarts never pile up
  tabs.

### Proof

`bin/seat/tests/test_arm_autoboot.sh`: 76 passed. Its herdr stand-in now lists a ghost pane first, which answers
`pane_not_found` to every verb. The new rows prove the arm is seated, nothing is run in the ghost, pi stands in a fresh
tab of the arm's workspace, and the next run finds that live pane.
