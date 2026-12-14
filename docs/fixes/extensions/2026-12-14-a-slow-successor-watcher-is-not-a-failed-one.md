# A slow successor watcher is not a failed one

## What was seen
The Pi watcher extension added `watcher: FAILED - Pi extension could not verify a ready successor watcher`
and `... the unready successor arm did not exit within 1000ms` to most wakes, while the arm stayed held.

## Cause
- The client (`bin/pi/syn-watch-arm.sh`) ran the handoff sweep and `seat-reap.sh --sweep` BEFORE it printed
  `watcher: started`. Measured on one loaded machine, a successor spent 9-26 s there. The extension waits 12 s.
- The extension retired a client by waiting for Node's `close`, which waits for every holder of the output
  pipes. A killed client left its sweep (or its poll `sleep`) holding them, so a dead client looked alive.

## Fix
- A successor runs both sweeps beside itself, under its own process name, one at a time, off the client's
  pipes. Their output is in `$STATE/.arm.sweep`. An ordinary arm is unchanged.
- The extension drops a dead client's pipes 200 ms after its `exit`.
- A successor past the ready window but still running is kept as the one arm and the wake is delivered.
  Silent for `BROKK_PI_ARM_SLOW_TIMEOUT_MS` (default 120 s), it is retired, reported and replaced.
- A client that ignores SIGTERM gets SIGKILL, so two arms are never left standing.

## Proof
`bun .agents/tests/pi-watch-successor.test.mjs` (`LOAD=24` adds busy loops). Against the previous code it
fails; with the fix it passes.
