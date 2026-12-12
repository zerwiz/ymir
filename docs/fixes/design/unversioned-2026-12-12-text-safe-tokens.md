# 2026-12-12 — the cloth gains text-safe tokens; danger and the faintest bone stop being used for words

**Component** design system (`midgard/design-system/tokens.css`, `docs/design.md`), Hlidskjalf (`styles/global.css`)
· **Errand** design steward (plan 259 §15.15)

## What was wrong

Two cloth colours were used for words and fail WCAG AA (4.5:1):

- `--ymir-danger` (`#c2584a`): 4.45:1 on the stone, 4.27 on a panel, 3.7 on its own wash, 3.2 on a bronze wash.
  Every repo sets error sentences in it, and the cloth's own `.status-danger` chip did too.
- `--ymir-text-3` (`#6b6250`): 3.24:1 on the stone, 2.99 on a card. Hlidskjalf's `.dim` uses it (found in #1054),
  and Valaskjálf's *idle* and *held* states copy it.

`docs/design.md` said "body 15px meets WCAG AA everywhere", which was not measured.

## What changed

- `tokens.css`: two new names, no value changed. `--ymir-danger-text: #cf7d72` (≥ 4.60:1) and
  `--ymir-text-quiet: #9d927c` (≥ 4.61:1), both measured on every canvas and wash. `.status-danger` now sets its
  words in `--ymir-danger-text`; `--ymir-text-3`'s comment says it is a mark, not words.
- `apps/hlidskjalf/src/styles/global.css`: `.dim` reads `--ymir-text-quiet` (was `--ymir-text-3`).
- `docs/design.md` §4.2: the two tokens, and measured contrast rules (words anywhere, words on the stone only, marks).
- `tests/test_cloth_contrast.py` (gate `cloth-contrast`, `bin/gates/checks.d/9312-cloth-contrast.sh`): reads
  `tokens.css`, composites each wash as the browser does, and fails when a text token drops under AA or a mark
  quietly passes.

## For the vendored copies

Gimlé (#100), Bilskirnir (`web/src/house-design/`, #13) and Landviði (#18) carry `tokens.css` byte for byte; after
this merges, each is updated with `cloth-sync.sh --update <commit>`. `bin/apps/tests/test_shared_copies.py` will
report an installed Bilskirnir or Óðrerir copy as drifted until then.

## Proof

`python3 tests/test_cloth_contrast.py`: 3 tests OK; it prints each token's worst ratio.
