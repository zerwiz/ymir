# The contract docs follow the slow successor

## What was seen
The harness integration and runtime docs still said every arm sweeps before the lock, and named neither the slow
successor wait nor `BROKK_PI_ARM_SLOW_TIMEOUT_MS`.

## Cause
The change to `.pi/extensions/gna-pi-watch.ts` and `bin/pi/syn-watch-arm.sh` shipped without its docs. Its fix note
also sat under `docs/fixes/harness/`, where the guard matches it to no touched path.

## Fix
The three docs state the current behaviour, each with a CHANGE LOG entry. The note moved to `docs/fixes/extensions/`.
