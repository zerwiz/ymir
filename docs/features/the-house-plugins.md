# Plugins in the House gate — pi packages, extensions, skill packs, a marketplace

## What it is

The Plugins room (`#/house/plugins` in Hlidskjalf) shows what extends your agents on this seat and lets you
add more, through the roads that already exist:

| Kind | Where it comes from | What you can do here |
|---|---|---|
| **pi packages** | pi's own package road (`pi list`, `pi install`, `pi remove`; pi keeps them in `~/.pi/agent/npm`) | install any; remove any that Ymir does not require |
| **Ymir's extensions** | the serving tree (`bin/seat/valknut-load.sh --ext-home`, the pinned runtime's `.pi/extensions`) | read; check that pi loads each once (`valknut-load.sh --check`). They ship with Ymir and change by pull request |
| **skill packs** | the vendor road (`bin/agents/skill-vendor-sync.sh`), landing on your home shelf | install; retire one in the Skills room |
| **the marketplace** | `registry/marketplace.yaml` — public items Ymir knows | install with one press |

The packages Ymir requires are named once, in `.agents/harnesses/pi.yaml` (`packages:`). They are marked
*required by Ymir*, and removing one is refused: it would remove a feature. One that is missing is named at
the top of the pi list.

## How to use it

- **Install from the marketplace:** press *Install <name>* on its card. A pi package runs `pi install`; a skill
  pack runs the vendor sync and is shipped to your home.
- **Install any pi package:** type `npm:<name>`, `npm:<name>@<version>`, `git:<repo>` or a GitHub URL and press
  *Install the package through pi*. After an install the one-home check runs, so you see at once whether pi
  still loads every extension once.
- **Remove a pi package:** *Remove <name>* beside it (not offered for a required one).
- **Check the one home:** *Check that pi loads them once* runs `bin/seat/valknut-load.sh --check` (about a
  minute) and lists the faults first.

pi package operations run from your home folder, so a checkout's own `.pi/extensions` never joins them.

## The JSON routes

```
GET  /api/house/plugins           {pi: {answered, packages[{source,name,required}], required[], missing[]},
                                   extensions: {tree, items[], check}, packs[], marketplace[{…, installed, required}]}
POST /api/house/plugins/check     valknut-load.sh --check  ->  {ok, rows[{label, verdict, ok}]}
POST /api/house/plugins/install   {kind: "pi-package" | "skill-pack", source}
POST /api/house/plugins/remove    {kind: "pi-package", source}   (409 for a required package)
```

## From a terminal

```bash
cd ~ && pi list
cd ~ && pi install npm:<package>
bin/seat/valknut-load.sh --check
bin/agents/skill-vendor-sync.sh --list
```

## Adding to the marketplace

Add an item to `registry/marketplace.yaml` by pull request: `id`, `kind` (`pi-package` or `skill-pack`),
`source`, one line of `what`, its `upstream` and `license`. Public facts only.

## If it does not work

- *"pi did not answer"* — the house's pi resolver (`bin/model/catalog.sh --which-pi`) found no pi on this seat.
- *"pi install refused"* — pi's own words follow; a network failure or an unknown package is the usual cause.
- The one-home check lists faults that are not about the package you installed: it judges the whole seat.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 3): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-plugins-room.md`.
