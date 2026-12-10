# The well bridge outlives its caller and keeps its log

**Date:** 2026-12-10 · **Component:** bridge (plan 405, F9)

## What was wrong

A seat's `:4602` bridge died mid-session. The cause was found in the journal and the process table. That seat's
roles own no `mimir` unit, so `mimir-bridge.sh --start` ran the bridge with nohup inside the caller's cgroup, which
was a desktop shell's own service. The bridge died when that session ended, and it dies again at every logout or
reboot. The next `--start` then truncated `mimir-bridge.log`, erasing the only evidence of why.

## The fix

`--start` stamps each start in the log and appends to it. It raises the bridge in this order: the seat's own
`mimir.service` where the roles install one; else its own transient user unit (`systemd-run --user
--unit=ymir-mimir-bridge`, `Restart=on-failure`, output appended to the log), out of the caller's cgroup; else nohup
(no user systemd, or `YMIR_BRIDGE_SYSTEMD_RUN=none`). `--stop` stops the transient unit through systemd. Whether such
a seat should own the bridge as a unit (the `dev` role) is a role decision for the operator.

## Proof

`bin/bridge/tests/test_mimir_bridge_detach.sh`, made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
