# Every restarting unit Ymir ships has a start limit

## What went wrong

kokoro-serve could not bind its port and restarted about every 70 s for eight days. Seven unit templates and
three scripts that write units (heart-doors, herdr-server, browserkill-note) restarted with `Restart=always` or
`on-failure` and no start limit, so any of them could do the same.

## What changed

Each now sets `StartLimitIntervalSec=600` and `StartLimitBurst=5` in `[Unit]` (in `[Service]` systemd ignores
them): five failed starts in ten minutes, then the unit rests failed with its reason in the journal. The kokoro
drop-in carries the same. Gate `unit-start-limit` (`bin/gates/checks/unit-start-limit-check.py`) fails any
restarting unit text, template or heredoc, that lacks the limit or puts it in the wrong section.

The ten failed units of the same night (eir-night, groa-agent, home-sync-clock, the five GitHub wardens, the
review seat, trouble-panel) are oneshot and timer-driven: they never restart on their own, so a start limit
changes nothing for them. Their causes are separate (the errand's report).

## Proof

`bin/gates/tests/test_unit_start_limit.sh`; `unit-template-check.sh --quiet` still passes (systemd reads every
key); `bin/engine/tests/test_units_drift.sh` passes. An installed unit takes the limit when its writer runs again
(`bin/engine/units.sh write`, Gróa's nightly step) or by hand.

## CHANGE LOG

- 2026-12-03 — written with the gate.
