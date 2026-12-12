# The Harnesses room after the design steward's review: an inline confirm that names the command and the seat

**Component:** hlidskjalf · the House gate (Harnesses room)

## What the steward found (PR #1067, plan 259 §15.15)

- Updating a harness CLI on a seat — a command run on another machine — asked through a native `window.confirm`
  (*OK* / *Cancel*).

## What changed

- `Harnesses.tsx`: *Update <harness> on <seat>* opens the inline confirm (`Confirm.tsx`, from #1057): *On <seat> this
  runs `<command>` (<road>). The new version is read back when it is done.* — *Update <harness> on <seat>* (focused) /
  *Keep the current version*; while it runs the button reads *Updating <harness> on <seat>…*; the outcome is the
  status line: *Updated <harness> on <seat>: <old> -> <new>.*, or *The update … failed: <reason>. The version it had is
  still there.*
- #1057–#1066's fixes merged up.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 49 pass. `npx tsc --noEmit`: clean.
- Real browser on a fixture seat with a stand-in harness: *Update Proof Harness on fixturehost* → the line *On
  fixturehost this runs fakeh update (its own updater). …* with the focus on the restated button → pressed →
  *Updated Proof Harness on fixturehost: harness-cli: Proof Harness 1.0.0 -> 1.1.0.* and the table read 1.1.0.
  Accessibility pass: 7 controls, none unnamed, none under 44 px, no text under AA.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
