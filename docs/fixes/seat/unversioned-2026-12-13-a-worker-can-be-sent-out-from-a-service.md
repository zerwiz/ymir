# seat · unversioned · 2026-12-13 — a worker can be sent out from a hall that runs as a service

## What happened

On 2026-12-13 Nanna, in Bilskirnir, asked to send Bragi out on an errand. The Allfather allowed it, and it failed with
`herdr-run: error: no herdr session — cannot seat an Eindri`. `bin/seat/herdr-run.sh` seated a worker only when
`HERDR_ENV=1`, which herdr sets only inside one of its panes. Bilskirnir runs as `bilskirnir.service` under systemd,
never in a pane, so no worker could ever be sent out from it, although the herdr server was running on the same
machine (`herdr session list` → `default running`). Bilskirnir is the Allfather's road when he is away.

## What changed

- `bin/seat/herdr-run.sh` — `can_seat_eindri()`: an Eindri is seated in a pane as before, or, outside a pane, when the
  herdr server answers (`herdr status --json` → `server.running`). Only the `eindri` verb takes this road; `run` and
  `available` keep the in-pane rule, so a scheduled step still runs inline and never grows a tab.
- `home_workspace()` outside a pane reads `herdr workspace list` and seats in the workspace the home names
  (`YMIR_HERDR_WORKSPACE`, a label or an id), else the arm's workspace (`arm`), where the helm sees its workers.
- `herdr-run.sh seat-available` says whether an Eindri can be seated from here, and in which workspace.
- `YMIR_HERDR_OUTSIDE=0` keeps the old in-pane-only rule.

## Proof

`bin/seat/tests/test_herdr_outside_pane.sh`, with a stand-in herdr: outside a pane with the server up an Eindri is
seated in `arm` (or the named workspace); with the server down, or with the switch off, it is refused with the reason;
`available` and `run` are unchanged outside a pane. **Not proved yet: a live send from Bilskirnir.** That is the first
thing to do after the pin carries it.
