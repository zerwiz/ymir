# Themes in the House gate — the house's look, chosen once

## What it is

Hlidskjalf already lets a window choose its accent and its density. The Themes room (`#/house/themes`) adds
**the house theme**: one choice, kept in your home, that every surface can wear — every seat's Hlidskjalf,
Bilskirnir and Landviði.

```
$YMIR_HOME/hodd/identity/theme.yaml     accent: <preset id | custom>, custom: "#rrggbb", density: comfortable | compact
```

## How to use it

- **Choose an accent:** press *Wear <name>* on a card; this window changes at once. Each card says what the
  accent may do on the cloth's dark ground:
  - *carries text* — 4.5:1 or more, fine for words and links;
  - *edges only* — 3:1 or more, fine for a border or a mark, not for text;
  - *too faint* — under 3:1.
  *Realm default* follows each realm's own colour.
- **Or your own colour:** pick it and press *Wear <colour> in this window*.
- **Density:** *Wear the comfortable spacing* or *Wear the compact spacing*.
- **Make it the house theme:** *Make this window's look the house theme* writes the file and ships it to the home.
- **Another window, another seat:** when a window wears something else, the room says *this window wears another*
  and offers *Wear the house theme in this window*.

The colours themselves are the cloth's (`midgard/design-system/tokens.css`) and the hall's own presets; nothing
here adds a colour to the design.

## The JSON routes

```
GET  /api/house/themes          {theme: {accent, custom, density} | null, presets[{id, name, tint, contrast}]}
POST /api/house/themes/save     {accent, custom?, density}
```

`contrast` is each preset's ratio against `--ymir-bg-0`, read from the token file, so another surface can decide
the same way.

## If it does not work

- *NOT shipped* — the theme is on this seat; `bin/vault/home-sync.sh status` says what waits.
- A window keeps its own look until you press *Wear the house theme in this window*; the house theme never
  overrides a window's choice by itself.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 7): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-themes-room.md`.
