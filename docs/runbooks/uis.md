# Runbook — the UIs: what each is for, and its door

Ymir's own windows are **halls**. They run on your machine only: loopback, no login, never tunnelled. **Gimlé** is the
team suite: hosted, shared, behind one sign-in.

| You want to | Open |
|---|---|
| see and steer the whole system | Hlidskjalf |
| watch the fleet's boards live | Óðrerir |
| code with an agent in a desktop window | Sessrúmnir |
| watch or run the agent factory | Smíðja |
| give an agent a business errand and watch it work | Bilskirnir |
| work with other people | Gimlé |

## Where the apps live

Hlidskjalf is in this repository. The others have their own repositories and install into their own homes.

```bash
bin/apps/app-path.sh --list          # every app: is it installed, and where
bin/apps/apps.sh list
bin/apps/apps.sh install <app>       # clone into its own home and build
bin/apps/apps.sh update <app>
bin/apps/apps.sh check <app>
bin/apps/apps.sh rollback <app>
```

While `bin/desk/in-call.sh holder` prints anything, do not restart apps.

## The halls

| Hall | For | Door | Port | Key (Omarchy) |
|---|---|---|---|---|
| **Hlidskjalf** | the control plane: workspaces, runs, the record, the fleet; the fleet views (workers, the Nornir review queue, every seat: [the-fleet-views](../features/the-fleet-views.md)) | `ymir raise`, then `ymir hlidskjalf` | 3888 (page), 3889 (API) | Super+Y |
| **Óðrerir** | the live hall board. It reads; it does not act | `ymir odrerir` | 4322 | Super+O |
| **Sessrúmnir** | the desktop seat over the pi coding agents | `ymir sessrumnir` | — | Super+B |
| **Smíðja** | the factory and its run viewer | `ymir smidja build`, `start`, `status`, `stop` | 8437 | Super+M |
| **Bilskirnir** | a room per agent, with its chat and screen | its launcher entry, or `start.sh` in its home (below) | 8787 | — |

```bash
ymir raise                               # lift the hall: page, API, schedule, bridges, board
ymir lower                               # lay it down
bin/desktop/desktop-place.sh plan        # which desktop each app would take
bin/desktop/hlidskjalf-doors.sh --toon   # every app's DevTools door and every agent's pane, up or down
```

Smíðja and Bilskirnir need installing first:

```bash
bin/apps/apps.sh install smidja
bin/apps/apps.sh install bilskirnir
"$(bin/apps/app-path.sh bilskirnir)"/start.sh --check    # what is up; changes nothing
```

`start.sh` raises it, `--stop` lowers it and `--headless` skips the window. More in `docs/features/bilskirnir.md`.

## Gimlé — the team suite

Gimlé has its own repository and runs on the fleet's heart. Its addresses are your deployment's own and are not
written here. One sign-in covers every surface.

| Surface | For | Built on |
|---|---|---|
| **gate** | sign in once; every surface trusts it | Authelia, with Dex for the tool login |
| **desk** (the hall page) | what is due, what was decided, what waits on you | Gimlé's own |
| **board** | projects, cards, cycles | Plane |
| **docs** | documents and databases, written together | AFFiNE |
| **whiteboard** | drawing, with an assistant | Excalidraw |
| **booking** | a client picks a time. The booking page is public on purpose | Cal.com |
| **Element** | team chat | Element (Matrix) |
| **code** | read and push code | Forgejo |
| **Bilskirnir** | the agents' rooms, hosted on the heart | Bilskirnir |

An agent reaches the Gimlé desk agent from the machine that runs the desk:

```bash
bin/agents/gimle-tell.sh --list
bin/agents/gimle-tell.sh --dry-run <handle|-> "<line>"
bin/agents/gimle-tell.sh --from <who> <handle|-> "<line>"
```

The suite's MCP gives agents the board, scoped to the places on their token. Writing is off unless the server was
started to allow it. See `docs/features/gimle-the-hall.md`.

## Planned

| Surface | State |
|---|---|
| one page for all logs, alarms and what needs you | **PLANNED** (plan 333, with plan 334) |
| every pane as a tile inside Bilskirnir, in full | **PLANNED** in part (plan 259); the room list and approval cards are described in its feature page |
| a login for Bilskirnir hosted beyond your private network | **PLANNED** (plan 259) |
| the rest of the suite's own build order, including tested restore | **PLANNED** (plan 285) |

## If it does not work

| Symptom | Do this |
|---|---|
| a hall does not open | `bin/apps/app-path.sh --list`, then `bin/agents/eir-doctor.sh check` |
| a launcher button does nothing | `bin/desktop/desktop-place.sh apply` |
| Smíðja says it is not installed | `bin/apps/apps.sh install smidja` |
| the Óðrerir board is stale | `bin/time/nornir-cron-start.sh --status`: its snapshot is a scheduled job |
| a line to Gimlé exits 3 | the desk is not running or not reading its inbox |

## Related

- [add an app](add-an-app.md) · [the runtime](runtime.md) · [the three loops](loops.md)
- `docs/features/hlidskjalf-the-control-plane.md` · `docs/features/the-halls-and-their-buttons.md`
- The private map of this fleet's apps, doors and addresses: `$YMIR_HOME/hodd/docs/architecture/`

## CHANGE LOG

- **2026-12-10** — written (errand `runbooks-loops-factories-uis`; plans 259, 285, 333).
- **2026-12-11** — the Hlidskjalf row names the fleet views (plan 395 items 17–19, plan 406 §10.4).
