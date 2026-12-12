# 2026-12-12 — targets for a finger and for a mouse

**Component** design system (`midgard/design-system/tokens.css`, `docs/design.md`) · **Errand** design steward
(plan 259 §15.15)

## What was wrong and what changed

The operator asked why the buttons on the new pages were so large. The cloth said *target size ≥44px* for every
pointer, so on a desktop every tab, button and sidebar row was 44 px tall. `tokens.css` now carries:
- `--ymir-tap` (44 px, a finger);
- `--ymir-tap-fine` (32 px, a mouse);
- `--ymir-target`: the fine size by default, and the full 44 px under `@media (pointer: coarse)`.

`docs/design.md` §7 says to use `var(--ymir-target)` and never either number at a call site. `tests/test_cloth_type.py`
checks that the finger size is 44 px, that the mouse size is 24 px or more (WCAG 2.5.8) and under 44, and that the media
query switches them.

## Proof

`python3 tests/test_cloth_type.py`: OK, with the new target test. `tests/test_cloth_contrast.py` is still OK, and
`design-check.sh` says *the cloth is one — 7 pairs agree*.
