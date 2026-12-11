# The Instructions room after the design steward's review: no modal, a visible hint, cloth type steps

**Component:** hlidskjalf · the House gate (Instructions room)

## What the steward found (PR #1059, plan 259 §15.15)

- Leaving a file with unsaved edits asked through a native `window.confirm` (*OK* / *Cancel*): a modal on a stage
  that is kept modal-free.
- The example of what to write lived only in the editor's placeholder, gone on the first keystroke.
- Pixel font sizes (12.5 px, and 10 px on the phone cards' labels) and a one-sided stripe on a failed check line.
- The danger button and the other cloth faults of #1057, which this branch now carries from it (merged up).

## What changed

- `Instructions.tsx`: switching files with unsaved edits opens an inline line — *Your edits to this file are not
  saved. Leave them and open the file for …?* — with *Leave without saving* (focused) and *Keep editing*; Escape keeps
  editing. The example is a visible hint under the editor, tied to it with `aria-describedby`.
- `house.css`: the check lines and the phone cards' labels use `--ymir-s-mono-s`; a failed check line has a full
  danger border; a `.house-hint` caption style.
- #1057's design fixes merged up into this branch (a merge commit; nothing rewritten).

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 27 pass (the cloth test now refuses a browser confirm, a px font
  size, a one-sided stripe). `npx tsc --noEmit`: clean.
- Real browser over DevTools on a fixture: unsaved text in the per-seat file, then *For every seat* → the inline line
  with the focus on *Leave without saving*; *Keep editing* kept the text and the file. The hint is visible and named
  by the editor. Accessibility pass: 10 controls, none unnamed, none under 44 px, no text under AA.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
