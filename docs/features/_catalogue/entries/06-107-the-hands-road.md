---
section: core-install-run-operate
---
| Fleet | **The hand's road** (`bin/fleet/road-up.sh --role hand` · `bin/fleet/road-lib.sh` · `bin/fleet/fleet-status.sh --last`) | A phone reaches the fleet through tailscale in userspace: one door raises, checks and lowers it, hands the sign-in over once, and asks every seat in the fleet registry for its hostname. The fleet status names the road that answered (`local` · `tailnet` · `tailnet-userspace` · `none` and why), records the measurement, and a declared seat with no road is red there and in the session digest | [Fleet roads](docs/features/fleet-roads.md) |

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
