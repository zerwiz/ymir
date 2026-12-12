# 2026-12-12 — the cloth gains a title step between the heading and display

**Component** design system (`midgard/design-system/tokens.css`, `docs/design.md`) · **Errand** design steward
(plan 259 §15.15)

## What was wrong

The cloth's type steps jumped from `--ymir-s-mono-l` (18 px) to `--ymir-s-display` (28–44 px). View and card titles
were 22–24 px, so when Gimlé's rooms and Bilskirnir's Library moved off pixel values (zerwiz/gimle#108,
zerwiz/bilskirnir#36), they shrank to 18 px. Nothing in between existed.

## What changed

- `tokens.css`: `--ymir-s-title: 22px / 28px`, between `--ymir-s-mono-l` and `--ymir-s-display`. It is a new name; no
  value changed.
- `docs/design.md` §4.1: the step in the scale table, and `s-mono-l` named for section heads too.
- `tests/test_cloth_type.py` (gate `cloth-type`, `bin/gates/checks.d/9314-cloth-type.sh`). Every fixed step must be
  `size / line-height` with the line-height at least the size. The steps must climb in order with no two sharing a
  size, and the title step must sit between the heading and display's smallest size.

## Proof

`python3 tests/test_cloth_type.py`: 3 tests OK. `tests/test_cloth_contrast.py` and `tests/test_cloth_fonts.py` still
OK, and `design-check.sh` says *the cloth is one — 7 pairs agree*.
