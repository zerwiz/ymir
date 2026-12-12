# The Plugins room after the design steward's review: an inline remove, the source forms shown, no stripe

**Component:** hlidskjalf · the House gate (Plugins room)

## What the steward found (PR #1062, plan 259 §15.15)

- Removing a package asked through a native `window.confirm` (*OK* / *Cancel*) — removal is the stake that most needs
  a named button.
- The source forms a package can be named by lived only in the placeholder.
- The danger mend here was the wrong form (a one-sided 3 px inset stripe) and belonged in #1057.

## What changed

- `Plugins.tsx`: *Remove <name>* opens the inline confirm (`Confirm.tsx`, from #1057): *pi stops loading <name> in new
  sessions. Sessions open now keep it until they end.* — *Remove <name> from pi* (focused) / *Keep it*, *Removing…*
  while it runs, the outcome in the status line. A visible hint under the source field names every form pi takes,
  tied to the field with `aria-describedby`.
- `house.css`: this branch's own danger block is gone; #1057's (full border, bone words, a wash on hover) is merged up.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 36 pass. `npx tsc --noEmit`: clean.
- Real browser over DevTools, scratch HOME: a non-required package (`npm:pi-hermes-memory`) installed through the room;
  *Remove pi-hermes-memory* → the inline line with the focus on *Remove pi-hermes-memory from pi* → *Removed
  npm:pi-hermes-memory from pi.*; the scratch `settings.json` lists only the required package again. A required package
  shows *required by Ymir* and no remove. Accessibility pass: 17 controls, none unnamed, none under 44 px, no text
  under AA.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
