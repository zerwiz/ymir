# The House's "down" tag reads at AA: bone words on a danger ground

**Component:** hlidskjalf · the House gate (house.css)

## What the steward found (re-review of PR #1057, plan 259 §15.15)

`.house-tag-bad` set its word in `--ymir-danger` (#c2584a): 4.11:1 on the panel, under AA. The mend had landed in
#1066 only, so #1057, #1059 and #1062 would ship the red word on their own.

## What changed

- `house.css`: `.house-tag-bad` keeps the danger in its border and a `--ymir-danger-dim` ground; the word is
  `--ymir-text-0`. The same three lines as #1066's, carried down to the first PR of the stack and merged up from here.

## Proof

- The same rule measured on #1066 in a real browser: the Connections room's *down* tags passed the accessibility pass
  (no text under AA) with these lines; before them the pass named `SPAN.house-tag house-tag-bad 4.11`.
- `bun test tests/house-cloth.test.ts`: passes (tokens only, braces balanced).

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change, at the design steward's re-review.
