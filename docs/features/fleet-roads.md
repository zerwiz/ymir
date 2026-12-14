# Fleet roads

The fleet's ssh roads as output of the registry.

Commands: `bin/fleet/roads.sh docs|check|status|install`.

## The hand: a phone's road to the fleet

**What it is.** A phone has no root, so tailscale runs as you, in userspace. `bin/fleet/road-up.sh --role hand`
raises it, hands you the sign-in once, and asks every seat in the fleet registry for its hostname over that road.

**What you need.** The `tailscale` package for the phone, an ssh key the other seats accept, and a row for each seat
in the fleet registry with its `tailnet` name and ssh `user`.

```bash
bin/fleet/road-up.sh --role hand             # raise, sign in, check
bin/fleet/road-up.sh --role hand check       # change nothing
bin/fleet/road-up.sh --role hand --at-login  # raise it at every login
bin/fleet/road-up.sh --role hand down        # lower it
```

**Which road answered.** `bin/fleet/fleet-status.sh` prints `local`, `tailnet`, `tailnet-userspace` or `none`, and
for `none` it says why. A seat with a tailnet name and no road is a red alarm, there and in the session digest.
`bin/fleet/fleet-status.sh --last` shows the last measurement and its age without probing.

**A seat that sleeps.** A handheld or a phone is off most of the time. Mark its row in the fleet registry
`"intermittent": true`. When it does not answer, its road reads `asleep`, with the time it was last seen. It is never
red and never an alarm, and an old nightly run on that seat is not red either. A seat without the mark that loses its
road is still red.

**Limits.** The digest shows the last measurement; it does not probe. A published HTTP door is not measured as a road.

**If it does not work.**

| It says | Do this |
|---|---|
| `tool: MISSING` | install the tailscale package, run it again |
| `sign-in: OWED` | open the link once; `--signin` shows it again |
| `seat X: none — no ssh user in the registry` | add `user` to that seat's row |
| `daemon: DOWN` | read the log it names |

## CHANGE LOG
- 2026-11-09 added.
- 2026-11-28 — the hand's userspace road and the named roads added (plan 393 P0 and P1).
- 2026-12-14 — intermittent seats read `asleep` (errand intermittent-seats, voice plan 20261214T144055).
