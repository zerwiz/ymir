# The House gate's Themes room: the house's look, chosen once

**Component:** hlidskjalf · the House gate

## What was missing

Plan 259 §15.8: *"Themes"* stood as **missing** (copy, small). Each Hlidskjalf window kept its own accent and
density in its own storage; nothing held the house's choice, so another seat or another surface (Bilskirnir,
Landviði) had nothing to wear the same from.

## What changed

- **The Themes room** (`server/house/rooms/70-themes.ts`, `src/gates/house/Themes.tsx`), built on the hall's
  existing accent presets (`src/data/realms.ts ACCENTS`) and density switch: a click changes this window; *Make
  this window's look the house theme* writes `hodd/identity/theme.yaml` in the home and ships it; *Wear the house
  theme in this window* takes it back. Each preset carries its WCAG contrast against `--ymir-bg-0`, read from the
  token file: *carries text* (4.5:1), *edges only* (3:1), *too faint*.
- **The House's tab row** (all seven rooms now): one line of whole words that scrolls sideways on a phone, each tab
  44 px — at 390 px seven tabs had broken their labels mid-word.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts` in `apps/hlidskjalf`: 61 pass (contrast is the WCAG ratio,
  the ground comes from the token file, a theme round trip, a preset and a custom colour saved, an unknown accent
  and a malformed colour refused).
- `npx tsc --noEmit` and `npm run build`: green; the House gate is its own lazy chunk (44.6 kB).
- `GET /api/house` answers all seven rooms: skills, instructions, plugins, connections, harnesses, snippets, themes.
- In a real browser over DevTools: on a fixture home with its own bare remote, *Wear Steel* → *Wear the compact
  spacing* → *Make this window's look the house theme* → *this window wears it*; the remote received
  `theme: the house wears violet, compact` with `accent: violet`, `density: compact`. Real data: no house theme
  chosen yet; the presets' contrasts on the cloth run from 4.45:1 to 12.95:1; 1440 (full page) and 390 (nothing
  overflows, the tab row scrolls); accessibility pass: 26 controls, none unnamed, none under 44 px, 55 text
  elements, none under AA.

## Not done

- Surfaces other than this room do not yet read `theme.yaml` by themselves; Bilskirnir (track B) and Landviði read
  the route when they build their look. No house theme was written to the operator's home.
- No proof from a release on a second machine (the fleet roads are down).

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 7): written with the change.
