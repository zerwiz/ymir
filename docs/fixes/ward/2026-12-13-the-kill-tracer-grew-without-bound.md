# The kill tracer grew without bound, so it restarts daily and is capped

**Date:** 2026-12-13 · **Component:** ward · **Door:** `bin/ward/browserkill-install.sh` · **Plan:** 242

## What was wrong

`browserkill-trace.service` (bpftrace running `browserkill.bt`) kept growing: its memory and swap together rose
from 197 MB to 270 MB over six hours, with a RAM peak above 400 MB. The script keeps no maps. The growth is
bpftrace's own symbol cache, filled by the `ustack(perf, …)` of the self-kill probe in the seated script: it loads
the symbol table of every program it symbolizes and never drops it.

The tracer's unit was also seated by hand: no file in the repository wrote it. The self-kill probe was too: it was
only in the script on the machine, so running the installer would have removed it.

## What changed

- `bin/ward/browserkill-install.sh` now writes `browserkill-trace.service`, with the lines the seated unit had and:
  `RuntimeMaxSec=1d` (the cache empties every day; the tracer is blind for a few seconds, `RestartSec=5` and the
  probe load), `MemoryMax=300M` as a backstop, and the start limit every restarting unit carries.
  `Restart=always` stays.
- `bin/ward/browserkill.bt` now carries the self-kill probe, copied from the seated script, beside the cgroup and
  OOM probes the seated script did not have yet.
- It enables the unit, keeps a dated copy of the one it replaces, and `--check` says whether the seated one is stale.

## What this does not do

- `MemoryMax` bounds RAM only. Past it the kernel moves pages to swap before it kills anything, so the daily
  restart is what bounds the total. `MemorySwapMax` would cap both; it is not set, because whether the tracer can
  start inside such a cap is not measured.
- The self-kill probe and its stacks are not removed: whether that hunt is closed is not measured. If it is closed,
  dropping `ustack` removes the growth at its source and is the better fix.
## Proof

`bash bin/ward/tests/test_browserkill_install.sh` reads the unit text out of the installer: four checks pass.
The installer needs root and was not run, and the joined probe script was not loaded.
