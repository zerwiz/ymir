# The Scans gate takes the design steward's four fixes

## What went wrong

The design steward's review of #1072 (plan 259 §15.15) found four faults in the new Scans gate: a 3 px coloured side
stripe marked each tone; the tab bar had tab roles but no arrow, Home or End keys; an unknown age printed nothing;
and sizes were pixel literals instead of the type scale.

## What changed

- `src/styles/scans.css`: a full 1 px border in the tone colour; sizes from `--ymir-s-mono-s`, `--ymir-s-caption`
  and `--ymir-s-body`; a red glyph reads `--ymir-danger-text` (#1063), falling back to bone until that token lands.
- `src/gates/Scans.tsx`: the WAI-ARIA tabs pattern (arrows move and select, Home and End go to the ends, only the
  selected tab is in the tab order); `age()` says "age unknown" for a missing age.
- The feature page's screenshots are retaken.

## Proof

`tsc --noEmit` clean. In Chromium over DevTools at 1440 and 390 px: no page errors, axe 0 violations, every control at
least 44 px; Arrow, Home and End keep focus on the selected tab.

## CHANGE LOG

- 2026-12-12 — written with the fixes (errand `bilskirnir-scans`, review on #1072).
