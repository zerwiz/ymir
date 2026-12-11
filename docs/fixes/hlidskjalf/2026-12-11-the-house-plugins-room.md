# The House gate's Plugins room: pi packages, extensions, skill packs and a marketplace

**Component:** hlidskjalf · the House gate · registry

## What was missing

Plan 259 §15.8: *"Plugins and a marketplace"* stood as **partly**: pi packages were installed by
`bin/pi/pi-ensure.sh` from the pi descriptor, Ymir's extensions were bound by `bin/seat/valknut-load.sh`, and
skill packs synced by `bin/agents/skill-vendor-sync.sh` — but nothing showed them together, and adding one
meant knowing the command.

## What changed

- **The Plugins room** (`server/house/rooms/30-plugins.ts`, `src/gates/house/Plugins.tsx`):
  - pi packages from `pi list`; install and remove through `pi install` / `pi remove`, run from `$HOME` so a
    checkout's `.pi/extensions` never joins them; the pi binary comes from `bin/model/catalog.sh --which-pi`
    (the gate's unit runs on a trimmed PATH). The required set is read from `.agents/harnesses/pi.yaml`
    `packages:`: marked, missing ones named, removal refused (409).
  - Ymir's extensions from the serving tree, with the purpose from its README table, read-only;
    `valknut-load.sh --check` on demand and after every install, faults listed first.
  - skill packs from the home shelf's `vendor/*/.source`; installing one goes through the Skills room's
    vendor road (`install` is now exported from `rooms/10-skills.ts`).
- **`registry/marketplace.yaml`** (new): six public items Ymir knows (five pi packages, one skill pack), each
  with its source, one line read from the package itself, upstream and licence.
- **The house cloth:** the danger button's red text read 3.82:1; it is now bone text on a danger edge
  (this also mends the Skills room's *Retire this skill*). Panel heads wrap their note under the title at
  390 px instead of breaking the title's word.

## Proof

- `bun test server/house/` in `apps/hlidskjalf`: 29 pass. The Plugins tests run a stand-in pi that records
  its arguments and working folder: the list, required and missing marks, the extension notes, an install run
  from HOME followed by the one-home check, a required package refused, a bad source (`npm:x && curl evil`)
  never reaching pi.
- `npx tsc --noEmit`: clean; the cloth test judges the new tab.
- In a real browser over DevTools (gate API and Vite from this worktree on spare ports):
  - **Real data, read-only:** five pi packages (four marked *required by Ymir*), 28 extensions in the serving tree, the vendor
    pack, the six marketplace items with their state. Screenshots at 1440 (full page) and 390; nothing
    overflows at 390. Accessibility pass: 13 controls, none unnamed, none under 44 px, 112 text elements,
    none under AA (after the danger-button fix).
  - **A real install on a scratch HOME** (the seat's own pi untouched): the scratch seat showed all four
    required packages missing; *Install pi-web-access* ran pi's own install, which wrote
    `"packages": ["npm:pi-web-access"]` into the scratch `settings.json` and the package into the scratch
    `~/.pi/agent/npm`, and the room reported *Installed npm:pi-web-access through pi*.

## Not done

- Removal was proved against the stand-in pi only; no package was removed from this seat.
- No proof from a release on a second machine (the fleet roads are down).

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 3): written with the change.
