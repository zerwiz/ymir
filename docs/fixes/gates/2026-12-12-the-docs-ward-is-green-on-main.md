# The docs-claims ward: twenty of twenty-one findings mended on main

**Date:** 2026-12-12 · **Component:** gates (Rule 27)

## What was wrong

`docs-claims-guard.sh` failed on `main` with 21 findings. It still read `FEATURES.md`, which left the tree when the
catalogue replaced it. Two `docs/house-cloth.md` rows named paths without their app (`src/components/…`) or in an app
that moved out (`apps/rodd/`). Eighteen lines in the lore, RULES/07, 09, 36, 53, 58, the design page and Brokk's card
name, on purpose, paths that live in other repositories now (Rödd, Sessrúmnir, Óðrerir, Smiðja, the collaboration kit)
or that a sentence records as moved out.

## The fix

- The ward reads `FEATURES.md` only where it exists.
- The two house-cloth rows name the real paths.
- The on-purpose paths are listed, with their reasons, in `docs/README-claims.waived`, the one place Rule 27 keeps
  written waivers.
- One finding stays: RULES/58 names the moved-out map tool's path, and any edit to that file trips the NDA gate on
  the protected name in the file's own name. It waits for the operator's word on that file.

## Proof

```
bash bin/gates/guards/docs-claims-guard.sh   # one finding left (RULES/58), was 21
```

## CHANGE LOG

- **2026-12-12** — forseti (the heart's PR loop), at the operator's word: "Fix all issues." Source: the ward run on
  `main` at `7b2a485cd`.
