# 2026-12-12 — the cloth's faces are served from the house

**Component** design system (`midgard/design-system/fonts.css`, `fonts/`) · **Errand** design steward (plan 259 §15.15)

## What was wrong

`tokens.css` asks for Cormorant, Newsreader and IBM Plex Mono, but the design system carried no font: each surface
had to link Google Fonts itself. Bilskirnir links nothing, so its screens fell back to Georgia and system mono; a
loopback or offline hall gets no faces at all, and every page tells Google who opened it.

## What changed

- `midgard/design-system/fonts/`: 23 woff2 files (Cormorant 400–700, Newsreader variable 200–800 upright and italic,
  IBM Plex Mono 300–600, Noto Sans Runic), latin, latin-ext and runic subsets, as Google Fonts serves them,
  unchanged; 904 KB in all. `fonts/OFL.txt` carries the SIL Open Font License 1.1 with each project's notice.
- `midgard/design-system/fonts.css`: one `@font-face` per file, relative URLs, `font-display: swap`, the
  `unicode-range` of each subset, so a page only downloads what it draws.
- `docs/design.md` §4.1 and §8, and the design system's README, say to import `fonts.css` beside `tokens.css`.
- `tests/test_cloth_fonts.py` (gate `cloth-fonts`): every face is a woff2 file here, no file is unnamed, the families
  are the ones `tokens.css` asks for, and the licence is beside them.

## Proof

`python3 tests/test_cloth_fonts.py`: 4 tests OK.
