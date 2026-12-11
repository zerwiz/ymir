# The House stylesheet lost a brace in a merge: desk styles were swallowed by a phone-only block

**Component:** hlidskjalf · the House gate (house.css)

## What happened

Carrying #1057's design fixes up into this branch, the hand-resolved conflict in `house.css` dropped the `}` that
closes the phone-only `@media (max-width: 780px)` block. Every rule after it — the skill list's chosen mark and the
inline confirm's frame — then applied only below 780 px. On a desk the confirm still worked (its buttons keep the
cloth's own `.btn`), but it lost its frame. The same fault rode up into every later branch of the stack. Found while
proving the Themes room, where the swatches measured 24 px instead of 44.

## What changed

- `house.css`: the `@media` block is closed again.
- `tests/house-cloth.test.ts`: a new test counts the stylesheet's braces outside comments and strings and fails on
  any imbalance, so a merge cannot swallow rules silently again.

## Proof

- `bun test tests/house-cloth.test.ts`: the new test passes here, and fails on the unmended file (depth 1).

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change.
