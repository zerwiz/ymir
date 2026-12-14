# Fix: a successor arm that cannot take the helm exits, and a systemd-armed seat spawns no successor

**Fault.** Every watcher cycle on a systemd-armed seat printed
`FAILED - could not verify a ready successor watcher` and
`FAILED - could not restore watcher continuity because the unready successor arm did not exit within 1000ms`.

**Cause.** `.pi/extensions/gna-pi-watch.ts` spawns the next client with `BROKK_WATCH_PREDECESSOR_ARM_PID` set, waits for
it to print `watcher: started|attached`, and retires an unready one inside `BROKK_WATCH_ARM_RETIRE_TIMEOUT_MS`
(1000 ms). On a seat whose arm is a systemd service (`.arm.lease` says `mode=systemd`) the helm is already held, so a
second arm beside it is never needed; the successor read-only exits were silent successes (exit 0) with no line the
extension could act on.

**Change.**
1. `bin/pi/syn-watch-arm.sh`: when `BROKK_WATCH_PREDECESSOR_ARM_PID` is set and the client cannot take the helm (pin
   refused, attach-only and not the owner, helm held by another session), it prints one
   `watcher: FAILED - successor cannot attach: <why>` line and exits 3 at once. An ordinary arm (no predecessor) keeps
   exit 0 and its read-only lines.
2. `.pi/extensions/gna-pi-watch.ts`: in the continuity path (`restoreAfterActionableClose`), when this session owns the
   lock and the lease is `mode=systemd` with a live pid for this state, the extension attaches to that arm and spawns no
   successor. A new `systemdArmHeld()` reads the lease.

**Measured (this tree, scratch state, no pin / not the owner).**
- Before: successor `--restart --attach-only` exits 0 with `watcher: attach-only - this session does not hold the helm`.
- After: exits 3 in 7–8 ms with `watcher: FAILED - successor cannot attach: helm refused: no pinned runtime is configured …`.
- Extension: with a live systemd lease, a wake is still delivered and no successor is spawned; without it, the successor
  is spawned with the predecessor named.

**Not claimed.** The idle loop the brief describes lives in the attached poll loop; a client that attaches to the service
prints `attached` and is ready, so its slow-start path (sweeps before `started`) was not reproduced here. The extension fix
removes the spawn on systemd seats altogether.

Tests: `bin/seat/tests/test_arm_successor.sh` (9 checks), `.agents/tests/pi-watch-keeper.test.mjs` (4 new checks).

### Files
- `bin/pi/syn-watch-arm.sh`
- `.pi/extensions/gna-pi-watch.ts`
- `bin/seat/tests/test_arm_successor.sh`
- `.agents/tests/pi-watch-keeper.test.mjs`

## CHANGE LOG

- 2026-12-11 — errand sindri-council-fix-road-canary-7cf51a68 (Hœnir's brief): created.
