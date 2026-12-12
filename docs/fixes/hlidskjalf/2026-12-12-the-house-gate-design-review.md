# The House gate after the design steward's review: AA danger, no modal, a real list, honest loading

**Component:** hlidskjalf · the House gate (Skills room and the shared cloth)

## What the steward found (PR #1057, plan 259 §15.15)

- The danger button's words were `--ymir-danger` on the panel: 3.82–4.45:1, under AA. The mend sat in a later PR of the
  stack, so this PR alone would have shipped it.
- The skill list claimed `role="listbox"` with `role="option"` buttons: one tab stop each and no arrow keys, so a
  screen reader announced a widget the keyboard could not drive.
- While the index loaded, the *all* chip read *all not set*: loading drawn as absence.
- Removing a skill asked through a native `window.confirm` (a modal, *OK* / *Cancel*).
- Font sizes in pixels (10, 11.5, 12, 12.5 px), 10 px below the cloth's smallest step; one-sided 3 px stripes on the
  note and the error.

## What changed

- `house.css`: `.house-danger` keeps its words in `--ymir-text-0`; the danger is the full border and a
  `--ymir-danger-dim` wash on hover. Every type size is a cloth step (`--ymir-s-mono-s` 12/16, `--ymir-s-mono-m` 14/20).
  The note and the error carry a full border, not a stripe.
- `Skills.tsx`: the list is a plain `<ul>` of buttons, the chosen one `aria-current="true"` with a full border; the
  chips read *all · reading…* until the index answers; *Retire this skill* / *Move off this shelf* opens an inline
  confirm (`src/gates/house/Confirm.tsx`, new): the question in a sentence, *Retire <skill>* (focused), *Keep it*,
  Escape keeps it, *Retiring…* while it runs, the outcome in the status line.
- `tests/house-cloth.test.ts` now also refuses, in every House file: a browser `confirm`/`alert`/`prompt`, a `px`
  font size, a one-sided stripe, and `role="listbox"`/`"option"`.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 19 pass. `npx tsc --noEmit`: clean.
- Real browser over DevTools, fixture home: on load the chips read *all · reading…*; the list has no ARIA role and
  the chosen skill `aria-current="true"`; *Retire this skill* opened the line *demo-skill/SKILL.md leaves the index
  and every search. Its files stay in your home, and Restore brings it back.* with the focus on *Retire demo-skill*;
  pressing it gave *Retired demo-skill*. Accessibility pass: 13 controls, none unnamed, none under 44 px, no text
  under AA.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's review.
