# The handoff sweep was the box's fork storm

## What went wrong

The arm runs `bin/agents/eindri-handoff.sh sweep` every cycle (5 s). Measured on a dev box: its cgroup ran
about 870 new processes a second and about one core, all day (its children had used ~50,000 CPU-seconds in
17.5 hours). The cause: a seat that finished silently was "marked done" with `sed s/^seat_state=.*/…/`, which
does nothing when the meta has no `seat_state=` line. 100 older metas had none (96 already had their report
filed), so each was re-examined every cycle forever, and each re-examination ran its own
`herdr agent list | python3`, a `git rev-list` and a sed per key.

## What changed

`mark_seat_done` appends `seat_state=done` and `state=done` when the line is missing. herdr is asked once per
sweep, not once per seat. A meta is read by the shell itself (`meta_get`), and the shelf names by parameter
expansion, so the sweep no longer forks per key or per file. A dead line (`git --version` per seat) is gone.

## Proof

`bin/agents/tests/test_handoff_sweep_cost.sh` — 200 old-shape metas: one herdr call, all 200 marked done, the
second sweep asks herdr nothing and forks ~500 (box noise included) against ~21,000 for the old sweep on the
same fixture. `bin/gates/tests/test_review_seat_verdict.sh` passes. `test_worker_speaks_to_helm.sh` fails 4 of 6
before and after this change alike (not touched here).

The arm runs the sweep from the pin each cycle, so a pin update is enough: no restart.

## CHANGE LOG

- 2026-12-03 — written with the fix.
