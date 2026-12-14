# The ear's doors start from the flat install again

**Date:** 2026-12-14 · **Component:** snotra (`systems/snotra/services/ear/snotra-{detect,capture,live}.sh`,
`bin/fleet/fleet-ensure.sh`, `bin/fleet/tests/test_ear_flat_install.sh`)

## What was wrong

The three doors sourced `loud-stop.sh` four folders up. The flat install (`~/.fleet`) has no tree above it, so they
stopped on `//bin/gates/loud-stop.sh: No such file or directory`. `snotra-detect.service` hit its start limit.

## What changed

Each door looks for the helper beside itself, then in the tree, and goes on without it if neither is there.
`fleet-ensure.sh` copies the helper into the flat install.

## Proof

`bash bin/fleet/tests/test_ear_flat_install.sh` runs each door from a flat folder, with and without the helper.
