## seat · unversioned · 2026-11-28 — a seat check writes nothing

### Why
`bin/seat/seat-surface.sh --check` rendered the seat files before checking them. Running
`bin/gates/tests/test_new_doors.sh` from a worktree therefore re-pointed the live seat files, which every harness reads
as its contract, at that worktree.

### What changed
`--check` only reads. An unrendered seat fails the check and names the command that renders it. Rendering stays with
`seat-surface.sh` (no argument), which install and update already run.

### Files
- `bin/seat/seat-surface.sh`
- `bin/gates/tests/test_seat_check_writes_nothing.sh`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
