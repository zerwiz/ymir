# seat · unversioned · 2026-12-12 — the arm is named the helm, so its pi takes the session lock

## What happened

On the heart `ymir-arm` restarted about 46 times from 13:40. Its journal said, at every pass:

```
ymir-arm: pi is up (pid 4038986, pane w3T:p4); waiting for its start-up to finish
ymir-arm: WARNING: the arm did not take the lock (owner: )            # first pass: the lock was free
ymir-arm: WARNING: the arm did not take the lock (owner: 4109045)     # later passes: the stand-in
ymir-arm: but pid 4038986 does not hold the lock
```

The arm pi had its channel but never the lock. Nobody drained the 167 tells and 147 reports, because
only the lock holder drains.

## Why

- `gna-pi-watch.ts` does not take a free lock at session start. Session start only starts the keeper.
  The keeper (`keepArmed`) takes a free lock, or one held only by the `lock-hold.sh` stand-in, only when
  the session is already the helm: `helm` is true (it has armed before) or `<state>/.pi-helm-pane` names
  its herdr pane (`isRememberedHelmPane`).
- `.pi-helm-pane` is written by `startArm`, which only runs for a session that is already the helm. A
  fresh arm pi could never become the helm. On the heart the file did not exist, so pi 4038986 waited
  for ever, even through three minutes with an empty lock and 90 seconds with the stand-in stopped.
- `arm-seat.sh` assumed the opposite ("the lock is taken once, at session start"). Its test stub did the
  same: the fake pi took a free lock when it started, so the test passed while the real arm never did.
- The reuse path (a live pi in the arm's pane) never parked the stand-in and never named the pane. It
  waited 180 s, warned, failed, and systemd restarted it. That loop never ends.
- Not the cause: the external `ymir-syn-watch` lease. The arm client (`bin/pi/syn-watch-arm.sh`)
  attaches to a live lease and prints `watcher: attached`, never `watcher: healthy`, so
  `classifyClose` never sees an "external healthy watcher". The client is never even started here,
  because `startArm` is never reached.
- Not evidence: `state/.pi-watch-extension-loaded` naming pid 123514. Every pi on the machine rewrites it
  while the stand-in holds the lock (the stand-in has no `.child`, so it reads as "missing", not "other").
  The arm pi does load `gna-pi-watch.ts`; it is in `~/.cache/ymir/arm-launch.sh`.

## What changed

- `bin/seat/arm-seat.sh` — `name_helm_pane` writes the arm's pane into
  `${BROKK_STATE_OVERRIDE:-<home>/state}/.pi-helm-pane` (the path the extension reads) before a new pi is
  launched. The seat is what makes the pane the arm, so the seat names it.
- `bin/seat/arm-seat.sh` — the reuse path: when the live arm pi does not hold the lock and the lock is free,
  or held only by the `lock-hold.sh` stand-in with no live `<lock>.child`, the pane is named the helm's and
  the stand-in is parked. pi's keeper takes the lock within seconds, in the same session, with its channel
  untouched; the stand-in is started again behind it. A lock any other live session holds is never taken.
- `bin/seat/tests/test_arm_autoboot.sh` — the fake pi now follows the extension's real rule (no take at
  session start; the keeper takes a free or stand-in lock only when the helm pane names it), and the
  seat-lock unit runs the real `lock-hold.sh`. New cases: the heart's reuse loop, a stand-in with a live
  arm child, and a lock another live session holds.

## Guard

`bash bin/seat/tests/test_arm_autoboot.sh`. Against the old `arm-seat.sh` the seating and reuse cases fail
("the arm did not take the lock"); with this change they pass.

## CHANGE LOG

- 2026-12-12 — filed with the errand `arm-takes-the-lock`, for forseti.
