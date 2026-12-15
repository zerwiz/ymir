# arm-send can address Rödd's seat

**Date:** 2026-12-15 · **Component:** fleet

**What was wrong.** `bin/fleet/arm-send.sh` could only hand a line to a machine's arm holder.

**What changed.** `arm-send.sh --to rodd <machine> "<line>"` puts the line in that machine's room, where Rödd's
watcher wakes her. A machine whose door is older than `--to rodd` is reported as FAILED, not as handed.
