# The Snippets room after the design steward's review: reading said as reading, places as radios, an inline retire

**Component:** hlidskjalf · the House gate (Snippets room)

## What the steward found (PR #1068, plan 259 §15.15)

- Before the list arrived every place chip read 0 (`counts[p] ?? 0`): unmeasured drawn as an empty count.
- The place was a native `<select>`, and retiring asked through a native `window.confirm`.

## What changed

- `Snippets.tsx`: until the list arrives the chips read *all places · reading…* and the form *Reading the places…*;
  after it, a counted 0 is drawn as 0. The place is a radio group (a fieldset with its legend; each row a 44 px label),
  all places in view. *Retire "<title>"* opens the inline confirm (`Confirm.tsx`): *"<title>" leaves the list. It stays
  in the home, and Restore brings it back.* — *Retire "<title>"* (focused) / *Keep it*, *Retiring…*, the outcome in the
  status line.
- `tests/house-a11y-pass.js`: a radio or a checkbox inside its label is measured by its label, the target a person
  presses.
- #1057–#1067's fixes merged up.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 56 pass. `npx tsc --noEmit`: clean.
- Real browser on a fixture home with its own remote: three places as radios, *Mine only* chosen; chips counted 0, 0, 1
  after the list arrived; *Retire "Review a pull request"* → the inline line with the focus on the restated button →
  *Retired "Review a pull request".*; *Show the retired ones* → *Restore* → *Restored "Review a pull request".*
  Accessibility pass: 22 controls, none unnamed, none under 44 px, no text under AA.

## Not done

- The loading moment passed before the browser's first read here; the same *reading…* pattern was seen on screen in the
  Skills room (#1057).

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
