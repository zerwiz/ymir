# The Themes room after the design steward's review: the house accent keeps the house's colours

**Component:** hlidskjalf · the House gate (Themes room)

## What the steward found (PR #1069, plan 259 §15.15)

- `POST /api/house/themes/save` took any `#rrggbb` as the house accent and shipped it to every surface: a second
  palette for the whole house in one click, blue and purple included (RULES/54).
- The worn swatch was marked by a one-sided inset stripe; the colour picker had no typed entry.

## What changed

- `server/house/rooms/70-themes.ts`: a window may wear any colour; the HOUSE accent is a preset, or a custom colour
  outside the band the house-colour ward refuses (hue 185°–330°, saturation ≥ 15 %, lightness 6 %–94 %) that reads at
  least 3:1 on the cloth's ground. A refusal is one plain sentence (*A house accent cannot be blue or purple (RULES/54):
  … Choose a bronze, steel, bone or blood — or keep it for this window only.*; *… reads only N:1 on the cloth's ground;
  a house accent needs at least 3:1 …*). The view also answers the ground colour it measures against.
- `Themes.tsx`: the refusal stays under *Make this window's look the house theme*, the button unchanged, with a hint
  that says the rule before anyone presses; the worn swatch has a full border, a tinted ground, a check and the word
  *worn*; a typed `#rrggbb` field beside the picker, its hint saying what is wrong as you type.
- `house-colour.allow`: one reasoned `fixture` line — the rule's own test must carry a blue and a purple to prove it
  refuses them.
- The House tab row's closing brace, lost in this branch's merge, is restored.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 64 pass (blue and purple refused, a warm colour passes, a faint
  one refused, steel is grey enough to pass, the save route refuses a blue in a sentence). `npx tsc --noEmit`: clean.
- Real browser on a fixture home: a typed blue worn by the window; *Make this window's look the house theme* →
  *Not made the house theme: A house accent cannot be blue or purple (RULES/54): … is. …* under the unchanged button,
  the window still wearing it; *Wear Steel* → *✓ worn* with a full border and no stripe → saved, *This is now the house
  theme · shipped to the home*.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
