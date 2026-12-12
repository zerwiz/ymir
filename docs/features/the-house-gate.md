# The House gate — extend the house from Hlidskjalf

## What it is

The House gate in Hlidskjalf (`#/house`) is where you extend the house: the skills on every shelf, the
instructions every agent loads, plugins, MCP connections, the harness CLIs, shared snippets and themes.
Each room is a view and a set of actions over what the house already has. None of them keeps a second
copy: a skill change goes through the skill index, a home change goes through `bin/vault/home-sync.sh`,
and so on.

It is track C of plan 259 (§15.9). Bilskirnir (track B) and Landviði (plan 406) read the same rooms
through their JSON routes, below.

## The rooms

Each room has its own page. Every room of track C is built.

- **Skills** — list, inspect, edit, install, retire and restore skills on every shelf:
  [the-house-skills.md](the-house-skills.md)

- **Instructions** — what every agent loads, and your own instructions rendered into every harness:
  [the-house-instructions.md](the-house-instructions.md)

- **Plugins** — pi packages, Ymir's own extensions, skill packs and a marketplace of public ones:
  [the-house-plugins.md](the-house-plugins.md)

- **Connections** — every MCP connection, its state, and a sign-in button where one is needed:
  [the-house-connections.md](the-house-connections.md)

- **Harnesses** — the harness CLIs on every seat, their versions, and an update by the road each came by:
  [the-house-harnesses.md](the-house-harnesses.md)

- **Snippets** — saved prompts in the home, shared per Gimlé place: [the-house-snippets.md](the-house-snippets.md)

- **Themes** — the house's accent and density, chosen once and worn by every surface: [the-house-themes.md](the-house-themes.md)

Two more rooms answer JSON only, read-only, for Bilskirnir's Library (plan 259 §15.14): **the session scores** and
**Gróa's update loop** — [the-house-library-doors.md](the-house-library-doors.md)

## What you need

- Hlidskjalf running (`scripts/start.sh`), opened on this machine. Every action answers only this machine's
  own window: a loopback address, the same origin, a JSON body. A request from anywhere else is refused.

## The JSON contract (for Bilskirnir and Landviði)

```
GET /api/house
```

answers every room with its routes:

```json
{ "doc": "docs/features/the-house-gate.md",
  "rooms": [ { "id": "skills", "label": "Skills", "deck": "…",
               "routes": [ { "method": "GET", "path": "/api/house/skills", "does": "…" } ] } ] }
```

Every room lives under `/api/house/<room>`. A `GET` reads; a `POST` acts and answers `{ "ok": true, … }` or
`{ "ok": false, "error": "<a sentence saying why>" }`. A change to the home carries `shipped`:
`{ "ok": true|false, "said": "<the last lines of home-sync.sh>" }`, so a surface can say whether the change
reached the home.

## How it is built (for a developer adding a room)

- **A room is a file.** The server finds its rooms by reading `apps/hlidskjalf/server/house/rooms/`; the page
  finds its tabs by reading `apps/hlidskjalf/src/gates/house/` (`import.meta.glob`). Adding a room adds two
  files and edits no list, so two branches never collide (the same shape as `bin/gates/checks.d/`).
- A room exports `room` (`id`, `label`, `deck`, `routes`, `handle`); a tab exports `tab` (`id`, `label`,
  `glyph`, `order`, `Component`). Shared helpers are in `server/house/lib.ts` (a bounded door runner, the
  own-window ward, `homeShip`) and `apps/hlidskjalf/src/gates/house/api.ts`.
- The tab wears the house cloth: tokens only, 44 px targets, AA contrast. `apps/hlidskjalf/tests/house-cloth.test.ts`
  refuses a hard-coded colour, a font that is not a token, or an emoji in any House file, and
  `apps/hlidskjalf/tests/house-a11y-pass.js` is the browser pass (names, target sizes, contrast) run over DevTools.

## Limits

- The gate shows this seat only. Another seat's rooms are read on that seat's own Hlidskjalf.

## If it does not work

- *"this action is taken only from this machine's own window"* — you opened the hall through a forward or
  another host. Open it on the machine itself.
- *"the gate did not answer in 60 s"* — the machine is overloaded; the read is retried when you open the
  tab again.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9): the gate written with its first room,
  Skills. Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-gate-and-its-skills-room.md`.
- 2026-12-11 — the same worker (item 2): the Instructions room is built; its line points at its page.
- 2026-12-11 — the same worker (item 3): the Plugins room is built; its line points at its page.
- 2026-12-11 — the same worker (item 4): the Connections room is built; its line points at its page.
- 2026-12-11 — the same worker (item 5): the Harnesses room is built; its line points at its page.
- 2026-12-11 — the same worker (item 6): the Snippets room is built; its line points at its page.
- 2026-12-11 — the same worker (item 7): the Themes room is built; every room's line points at its page; the House's tab row keeps whole words on one line that scrolls sideways on a phone.
- 2026-12-12 — the same worker (plan 259 §15.14): the two read-only Library doors are named here.
