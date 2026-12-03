# Garmr's hound reads its seen list once, and skips build artefacts

## What went wrong

`_close` re-read the whole `exec_seen.txt` into a new set for every exec. Measured on a dev box: 5,207 lines,
544 KB, 3,834 of them cargo and rustdoc test binaries, growing with every build. A fork storm of about 1,400
execs a second made the root hound burn about half a core (4 days 22 hours of CPU in 9 days).

## What changed

The seen set is read once per process and grown in memory. Paths that match `hound.exec.throwaway` (default:
cargo `target/` dirs and `rustdoctest*`) are counted in `state/hound.throwaway_execs`, never stored, never
reported one by one. Old artefact lines in the file are dropped from memory when it is read.

## Proof

`tests/test_garmr_hound_exec_cost.py` — 10,000 exec groups cost one read and fit a 2 CPU-second budget (the old
code: no cache, about 9 s for the same work). The service runs from the pin as root; it takes the change after a
pin update and `sudo systemctl restart garmr-hound`.

## CHANGE LOG

- 2026-12-03 — written with the fix.
